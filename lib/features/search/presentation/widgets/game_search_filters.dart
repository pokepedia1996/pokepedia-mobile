import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/catalog/catalog_filter_repository.dart';
import '../../../../core/catalog/game_filters.dart';
import '../../../../core/catalog/tcg_games.dart';
import '../../../../core/catalog/tcg_preference.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../shared/widgets/app_network_image.dart';
import '../../../../shared/widgets/card_language_badge.dart';
import '../../repository/models/advanced_search_query.dart';
import '../../repository/search_repository.dart';
import '../../usecase/search_notifier.dart';
import '../advanced_search_page.dart' show HpRangeField, SearchTextField;
import 'search_filter_controls.dart';

/// The multi-TCG "Filter Pencarian" form — web's `AdvancedFilterPanel` on
/// the multi-game catalog: card name and illustrator, a chip per TCG, and a
/// "Filter khusus" section for each chip ticked, its fields generated from
/// the game's configuration (`get_catalog_filter_options`).
///
/// A section only narrows its own game's cards, and the search covers the
/// TCGs the preference shows; a section for a TCG outside it says so and
/// offers to add it.
class GameSearchFilterForm extends ConsumerWidget {
  const GameSearchFilterForm({
    super.key,
    required this.state,
    required this.notifier,
    this.onSubmitted,
  });

  final SearchState state;
  final SearchNotifier notifier;

  /// Fired once a search has been dispatched, so the panel can close.
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = state.query;
    final view = ref.watch(tcgPreferenceProvider);
    final scope = ref.watch(catalogScopeProvider);
    final games = [
      for (final entry in groupCatalogsByGame(view.catalogs)) entry.game,
    ];
    final picked = [
      for (final game in query.groups.keys)
        if (games.contains(game)) game,
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        border: Border.all(color: context.borderColor),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SearchTextField(
            value: query.name,
            hint: 'Cari nama kartu...',
            prefix: Icon(
              LucideIcons.search,
              size: 18,
              color: context.mutedForeground,
            ),
            onChanged: notifier.setQuery,
            onSubmitted: (_) => _submit(context),
          ),
          const SizedBox(height: 8),
          SearchTextField(
            value: query.illustrator,
            hint: 'Cari ilustrator...',
            prefix: Icon(
              LucideIcons.brush,
              size: 18,
              color: context.mutedForeground,
            ),
            onChanged: notifier.setIllustrator,
            onSubmitted: (_) => _submit(context),
          ),
          const SizedBox(height: 12),
          _GameChips(
            games: games,
            picked: picked,
            onChanged: notifier.setGames,
          ),
          if (picked.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _Note(
                text:
                    'Pilih TCG untuk filter khusus. Filter hanya berlaku '
                    'untuk kartu TCG itu.',
              ),
            ),
          for (final game in picked)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _GameSection(
                game: game,
                group: query.groups[game] ?? SearchGameGroup.empty,
                scope: scope ?? CatalogScope.all,
                notifier: notifier,
              ),
            ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (state.hasAnyFilter || state.hasSearched) ...[
                OutlinedButton.icon(
                  onPressed: notifier.reset,
                  icon: const Icon(LucideIcons.refreshCw, size: 14),
                  label: const Text('Reset'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.appColors.error,
                    side: BorderSide(
                      color: context.appColors.error.withValues(alpha: 0.5),
                    ),
                    minimumSize: const Size(0, 38),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              ElevatedButton.icon(
                onPressed: !state.hasAnyFilter || state.loading
                    ? null
                    : () => _submit(context),
                icon: const Icon(LucideIcons.search, size: 16),
                label: const Text('Terapkan Filter'),
                style: ElevatedButton.styleFrom(minimumSize: const Size(0, 38)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _submit(BuildContext context) {
    if (!state.hasAnyFilter || state.loading) return;
    FocusScope.of(context).unfocus();
    notifier.search();
    onSubmitted?.call();
  }
}

/// A chip per TCG, three to a row — web's `GameChips`.
class _GameChips extends StatelessWidget {
  const _GameChips({
    required this.games,
    required this.picked,
    required this.onChanged,
  });

  final List<String> games;
  final List<String> picked;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final width = (constraints.maxWidth - gap * 2) / 3;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final game in games)
              SizedBox(
                width: width,
                child: Semantics(
                  button: true,
                  selected: picked.contains(game),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.full),
                    onTap: () => onChanged(
                      picked.contains(game)
                          ? [
                              for (final g in picked)
                                if (g != game) g,
                            ]
                          : [...picked, game],
                    ),
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: picked.contains(game) ? colors.onSurface : null,
                        border: Border.all(
                          color: picked.contains(game)
                              ? colors.onSurface
                              : context.borderColor,
                        ),
                        borderRadius: BorderRadius.circular(AppRadius.full),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _GameLogo(game: game, size: 18),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              TcgGame.shortName(game),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.captionSemibold(
                                picked.contains(game)
                                    ? colors.surface
                                    : colors.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A game's mark: its first catalog's badge, which is the game's logo for
/// every TCG but Pokémon, whose chip shows Pokémon's own logo.
class _GameLogo extends ConsumerWidget {
  const _GameLogo({required this.game, required this.size});

  final String game;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalogs = ref.watch(tcgPreferenceProvider).catalogs;
    final catalog = catalogs.where((c) => c.game == game).firstOrNull;
    if (catalog == null) return SizedBox(width: size, height: size);
    if (catalog.isPokemon) {
      final logo = TcgGame.logoUrl(game);
      if (logo != null) {
        return SizedBox(
          width: size,
          height: size,
          child: cachedNetworkImage(
            logo,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) =>
                CardLanguageBadge(language: catalog, size: size),
          ),
        );
      }
    }
    return CardLanguageBadge(language: catalog, size: size);
  }
}

/// One game's "Filter khusus" section — web's `GameFilterGroups` entry.
class _GameSection extends ConsumerWidget {
  const _GameSection({
    required this.game,
    required this.group,
    required this.scope,
    required this.notifier,
  });

  final String game;
  final SearchGameGroup group;
  final CatalogScope scope;
  final SearchNotifier notifier;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appColors;
    final options = ref.watch(
      gameFilterOptionsProvider((game: game, scope: scope)),
    );
    final loaded = options.valueOrNull;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.6),
        border: Border.all(color: context.borderColor),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Filter khusus ${TcgGame.shortName(game)}',
                  style: AppTypography.bodySmSemibold(colors.onSurface),
                ),
              ),
              InkWell(
                onTap: () => notifier.resetGroup(game),
                borderRadius: BorderRadius.circular(AppRadius.xs),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Text(
                    'Reset',
                    style: AppTypography.captionSemibold(colors.primary),
                  ),
                ),
              ),
            ],
          ),
          _InactiveGameNote(game: game),
          const SizedBox(height: 8),
          if (loaded == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(minHeight: 2),
            )
          else ...[
            _TwoColumn(
              children: [
                for (final definition in loaded.definitions)
                  _ConfiguredField(
                    definition: definition,
                    value: group.filters[definition.key],
                    onChanged: (value) =>
                        notifier.setGroupFilter(game, definition.key, value),
                  ),
              ],
            ),
            if (loaded.expansions.isNotEmpty) ...[
              const SizedBox(height: 8),
              ExpansionFilterControl(
                expansions: [
                  for (final expansion in loaded.expansions)
                    SearchExpansionOption(
                      code: expansion.code,
                      name: expansion.name,
                      series: expansion.series.isEmpty
                          ? 'Lainnya'
                          : expansion.series,
                    ),
                ],
                selected: group.expansions,
                onToggle: (code) {
                  final next = {...group.expansions};
                  if (!next.add(code)) next.remove(code);
                  notifier.setGroupExpansions(game, next);
                },
                onToggleSeries: (codes) {
                  final next = {...group.expansions};
                  final all = codes.every(next.contains);
                  for (final code in codes) {
                    all ? next.remove(code) : next.add(code);
                  }
                  notifier.setGroupExpansions(game, next);
                },
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// A section for a TCG the preference doesn't show: its filter can't match
/// anything until the TCG is shown — web's `InactiveGameNote`.
class _InactiveGameNote extends ConsumerWidget {
  const _InactiveGameNote({required this.game});

  final String game;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(tcgPreferenceProvider);
    final catalogs = [
      for (final catalog in view.catalogs)
        if (catalog.game == game) catalog,
    ];
    if (catalogs.isEmpty || catalogs.any((c) => view.includes(c.raw))) {
      return const SizedBox.shrink();
    }
    final suggested = preferredCatalogOf(catalogs);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: _Note(
        text:
            '${TcgGame.shortName(game)} belum aktif di preferensi TCG-mu, '
            'jadi filter ini belum berpengaruh.',
        action: 'Aktifkan ${suggested.tcgLabel}',
        onAction: () => ref.addTcgCatalog(suggested.raw).catchError((_) {}),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: context.appColors.secondary,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: AppTypography.caption(context.mutedForeground)),
          if (action != null)
            GestureDetector(
              onTap: onAction,
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  action!,
                  style: AppTypography.captionSemibold(
                    context.appColors.primary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Two fields to a row; a range or text field takes a row of its own, as
/// web gives it two columns.
class _TwoColumn extends StatelessWidget {
  const _TwoColumn({required this.children});

  final List<_ConfiguredField> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final half = (constraints.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final child in children)
              SizedBox(
                width: child.definition.control == GameFilterControl.multiselect
                    ? half
                    : constraints.maxWidth,
                child: child,
              ),
          ],
        );
      },
    );
  }
}

/// One configured filter as the control its definition names — web's
/// `ConfiguredField`.
class _ConfiguredField extends StatelessWidget {
  const _ConfiguredField({
    required this.definition,
    required this.value,
    required this.onChanged,
  });

  final GameFilterDefinition definition;
  final CatalogFilterValue? value;
  final ValueChanged<CatalogFilterValue?> onChanged;

  /// A stepper suits a short range of whole numbers (Marvel's level 1–6);
  /// anything wider or open-ended gets two number fields.
  static const _maxStepperSpan = 10;

  @override
  Widget build(BuildContext context) {
    switch (definition.control) {
      case GameFilterControl.multiselect:
        final selected = switch (value) {
          OptionsFilterValue(:final values) => values,
          _ => const <String>[],
        };
        return FilterDropdownButton(
          label: definition.label,
          selectedCount: selected.length,
          options: [
            for (final option in definition.options)
              FilterOption(
                label: option.label,
                selected: selected.contains(option.value),
                onToggle: () => onChanged(
                  OptionsFilterValue(
                    selected.contains(option.value)
                        ? [
                            for (final v in selected)
                              if (v != option.value) v,
                          ]
                        : [...selected, option.value],
                  ),
                ),
              ),
          ],
        );
      case GameFilterControl.text:
        return SearchTextField(
          value: switch (value) {
            TextFilterValue(:final text) => text,
            _ => '',
          },
          hint: definition.label,
          prefix: Icon(
            LucideIcons.search,
            size: 18,
            color: context.mutedForeground,
          ),
          onChanged: (text) => onChanged(TextFilterValue(text)),
        );
      case GameFilterControl.range:
        final range = switch (value) {
          RangeFilterValue() => value as RangeFilterValue,
          _ => const RangeFilterValue(),
        };
        final min = definition.min;
        final max = definition.max;
        if (min != null && max != null && max - min <= _maxStepperSpan) {
          return RangeControl(
            label: definition.label,
            min: min.toInt(),
            max: max.toInt(),
            valueMin: range.min?.toInt(),
            valueMax: range.max?.toInt(),
            onChanged: (lo, hi) =>
                onChanged(RangeFilterValue(min: lo, max: hi)),
          );
        }
        return HpRangeField(
          label: definition.label,
          minHint: min == null ? 'Min' : 'Min: ${min.toInt()}',
          maxHint: max == null ? 'Max' : 'Max: ${max.toInt()}',
          min: range.min?.toInt(),
          max: range.max?.toInt(),
          onChanged: (lo, hi) => onChanged(RangeFilterValue(min: lo, max: hi)),
        );
    }
  }
}

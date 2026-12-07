import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'app_search_field.dart';
import '../../core/theme/app_radius.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../models/card_model.dart';
import '../models/pokemon_type.dart';
import '../utils/card_filtering.dart';
import 'language_filter_chip.dart';
import 'type_icon.dart';
import 'view_mode_toggle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/catalog_language_provider.dart';

/// Ports `components/card/card-filters.tsx` + `SortDropdown` +
/// `ViewToggle` — the search box, facet filter chips, sort picker and
/// grid/list toggle shown above a card grid.
class CardFilterBar extends StatefulWidget {
  const CardFilterBar({
    super.key,
    required this.cards,
    required this.filters,
    required this.onFiltersChanged,
    required this.sortBy,
    required this.onSortChanged,
    required this.viewMode,
    required this.onViewModeChanged,
    this.ownershipFilter,
    this.onOwnershipChanged,
    this.showSearch = true,
    this.optionsOverride,
    this.sortOptions = cardSortOptionsWithinPack,
    this.languages,
    this.onLanguagesChanged,
  });

  final List<CardModel> cards;
  final CardFilters filters;
  final ValueChanged<CardFilters> onFiltersChanged;
  final CardSortOption sortBy;
  final ValueChanged<CardSortOption> onSortChanged;
  final CardViewMode viewMode;
  final ValueChanged<CardViewMode> onViewModeChanged;

  /// Only shown when non-null — mirrors the web only rendering the
  /// "Koleksi" facet for signed-in users.
  final OwnershipFilter? ownershipFilter;
  final ValueChanged<OwnershipFilter>? onOwnershipChanged;

  /// Off where the page carries its own search box higher up, so the query
  /// isn't asked for twice on one screen.
  final bool showSearch;

  /// Web's `optionsOverride`. Facets are normally derived from [cards], which
  /// is right for a list that is all there — but a page that filters
  /// server-side gets back only what already matches, so deriving from it
  /// would leave the seller unable to switch to any other value. Pass the
  /// catalog's own options there.
  final CardFilterOptions? optionsOverride;

  /// Which sorts to offer. Defaults to the within-one-pack set; a list that
  /// spans expansions passes [CardSortOption.values].
  final List<CardSortOption> sortOptions;

  /// Web's "Bahasa" filter. Shown only when [onLanguagesChanged] is given,
  /// as the panel's first section: an ID, EN and JP print share a name and
  /// art, so it is usually the first thing a search needs narrowing by.
  /// Empty means every language.
  final Set<CardLanguage>? languages;
  final ValueChanged<Set<CardLanguage>>? onLanguagesChanged;

  @override
  State<CardFilterBar> createState() => _CardFilterBarState();
}

class _CardFilterBarState extends State<CardFilterBar> {
  bool _panelOpen = false;

  @override
  Widget build(BuildContext context) {
    final options =
        widget.optionsOverride ?? deriveCardFilterOptions(widget.cards);
    final ownershipActive =
        widget.ownershipFilter != null &&
        widget.ownershipFilter != OwnershipFilter.all;
    final languages = widget.languages ?? const <CardLanguage>{};
    final activeCount =
        widget.filters.activeCount +
        (ownershipActive ? 1 : 0) +
        // Counted only where the bar offers it — a page that doesn't can't
        // show the buyer what they would be clearing.
        (widget.onLanguagesChanged == null ? 0 : languages.length);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showSearch) ...[
          CardSearchField(
            value: widget.filters.search,
            onChanged: (v) =>
                widget.onFiltersChanged(widget.filters.copyWith(search: v)),
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            _FilterToggleButton(
              activeCount: activeCount,
              open: _panelOpen,
              onTap: () => setState(() => _panelOpen = !_panelOpen),
            ),
            const Spacer(),
            _SortButton(
              sortBy: widget.sortBy,
              options: widget.sortOptions,
              onChanged: widget.onSortChanged,
            ),
            const SizedBox(width: 8),
            ViewModeToggle(
              value: widget.viewMode,
              onChanged: widget.onViewModeChanged,
            ),
          ],
        ),
        if (_panelOpen) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.onLanguagesChanged != null)
                  _LanguageSection(
                    selected: languages,
                    onToggle: (v) =>
                        widget.onLanguagesChanged!(_toggled(languages, v)),
                  ),
                _ChipSection<CardCategory>(
                  label: 'Kategori',
                  options: options.categories,
                  selected: widget.filters.categories,
                  labelOf: (v) => v.labelId,
                  onToggle: (v) => widget.onFiltersChanged(
                    widget.filters.copyWith(
                      categories: _toggled(widget.filters.categories, v),
                    ),
                  ),
                ),
                _ChipSection<PokemonType>(
                  label: 'Tipe',
                  options: options.types,
                  selected: widget.filters.types,
                  labelOf: (v) => v.labelId,
                  iconOf: (v) => TypeIcon(type: v, size: 16),
                  onToggle: (v) => widget.onFiltersChanged(
                    widget.filters.copyWith(
                      types: _toggled(widget.filters.types, v),
                    ),
                  ),
                ),
                _ChipSection<String>(
                  label: 'Kelangkaan',
                  options: options.rarities,
                  selected: widget.filters.rarities,
                  labelOf: (v) => v,
                  onToggle: (v) => widget.onFiltersChanged(
                    widget.filters.copyWith(
                      rarities: _toggled(widget.filters.rarities, v),
                    ),
                  ),
                ),
                if (options.evolutionStages.isNotEmpty)
                  _ChipSection<EvolutionStage>(
                    label: 'Evolusi',
                    options: options.evolutionStages,
                    selected: widget.filters.evolutionStages,
                    labelOf: (v) => v.labelId,
                    onToggle: (v) => widget.onFiltersChanged(
                      widget.filters.copyWith(
                        evolutionStages: _toggled(
                          widget.filters.evolutionStages,
                          v,
                        ),
                      ),
                    ),
                  ),
                if (options.trainerSubtypes.isNotEmpty)
                  _ChipSection<TrainerSubtype>(
                    label: 'Subtipe',
                    options: options.trainerSubtypes,
                    selected: widget.filters.trainerSubtypes,
                    labelOf: (v) => v.labelId,
                    onToggle: (v) => widget.onFiltersChanged(
                      widget.filters.copyWith(
                        trainerSubtypes: _toggled(
                          widget.filters.trainerSubtypes,
                          v,
                        ),
                      ),
                    ),
                  ),
                if (options.regulationMarks.isNotEmpty)
                  _ChipSection<String>(
                    label: 'Regulasi',
                    options: options.regulationMarks,
                    selected: widget.filters.regulationMarks,
                    labelOf: (v) => v,
                    onToggle: (v) => widget.onFiltersChanged(
                      widget.filters.copyWith(
                        regulationMarks: _toggled(
                          widget.filters.regulationMarks,
                          v,
                        ),
                      ),
                    ),
                  ),
                if (widget.onOwnershipChanged != null)
                  _ChipSection<OwnershipFilter>(
                    label: 'Koleksi',
                    options: const [
                      OwnershipFilter.owned,
                      OwnershipFilter.notOwned,
                    ],
                    selected: {
                      if (widget.ownershipFilter != null &&
                          widget.ownershipFilter != OwnershipFilter.all)
                        widget.ownershipFilter!,
                    },
                    labelOf: (v) => v == OwnershipFilter.owned
                        ? 'Dimiliki'
                        : 'Belum Dimiliki',
                    onToggle: (v) => widget.onOwnershipChanged!(
                      widget.ownershipFilter == v ? OwnershipFilter.all : v,
                    ),
                  ),
                if (activeCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          widget.onFiltersChanged(
                            widget.filters.clearedKeepingSearch(),
                          );
                          widget.onOwnershipChanged?.call(OwnershipFilter.all);
                          if (languages.isNotEmpty) {
                            widget.onLanguagesChanged?.call(const {});
                          }
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: context.appColors.error,
                          side: BorderSide(
                            color: context.appColors.error.withValues(
                              alpha: 0.4,
                            ),
                          ),
                        ),
                        icon: const Icon(LucideIcons.x, size: 14),
                        label: Text('Hapus filter ($activeCount)'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Set<T> _toggled<T>(Set<T> current, T value) {
    final next = {...current};
    if (!next.add(value)) next.remove(value);
    return next;
  }
}

/// The card search box — shared so a page can lift it out of the filter bar
/// and put it somewhere of its own.
class CardSearchField extends StatefulWidget {
  const CardSearchField({
    super.key,
    required this.value,
    required this.onChanged,
    this.hintText = 'Cari koleksimu',
  });

  final String value;
  final ValueChanged<String> onChanged;
  final String hintText;

  @override
  State<CardSearchField> createState() => _CardSearchFieldState();
}

class _CardSearchFieldState extends State<CardSearchField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // AppSearchField already stands 40 tall and carries its own clear
    // button, so the old dense/roomy split and hand-rolled suffix are gone:
    // one search bar, the same everywhere.
    final field = AppSearchField(
      hintText: widget.hintText,
      controller: _controller,
      onChanged: widget.onChanged,
    );

    // A fixed floor rather than letting the padding decide: the box shrinks,
    // the thing you have to hit doesn't.
    return field;
  }
}

class _FilterToggleButton extends StatelessWidget {
  const _FilterToggleButton({
    required this.activeCount,
    required this.open,
    required this.onTap,
  });

  final int activeCount;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final active = activeCount > 0;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: active
              ? colors.primary.withValues(alpha: 0.1)
              : Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(
            color: active
                ? colors.primary.withValues(alpha: 0.4)
                : context.borderColor,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.listFilter,
              size: 16,
              color: active ? colors.primary : context.mutedForeground,
            ),
            const SizedBox(width: 6),
            Text(
              'Filter',
              style: AppTypography.captionSemibold(
                active ? colors.primary : context.mutedForeground,
              ),
            ),
            if (active) ...[
              const SizedBox(width: 6),
              Container(
                width: 18,
                height: 18,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$activeCount',
                  style: AppTypography.badge(Colors.white),
                ),
              ),
            ],
            const SizedBox(width: 4),
            Icon(
              open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
              size: 16,
              color: active ? colors.primary : context.mutedForeground,
            ),
          ],
        ),
      ),
    );
  }
}

class _SortButton extends StatelessWidget {
  const _SortButton({
    required this.sortBy,
    required this.options,
    required this.onChanged,
  });

  final CardSortOption sortBy;
  final List<CardSortOption> options;
  final ValueChanged<CardSortOption> onChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<CardSortOption>(
      initialValue: sortBy,
      onSelected: onChanged,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      itemBuilder: (context) => [
        for (final option in options)
          PopupMenuItem(
            value: option,
            child: Row(
              children: [
                if (option == sortBy)
                  Icon(
                    LucideIcons.check,
                    size: 16,
                    color: context.appColors.primary,
                  )
                else
                  const SizedBox(width: 16),
                const SizedBox(width: 8),
                Text(option.label),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: context.borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              sortBy.label,
              style: AppTypography.captionSemibold(context.mutedForeground),
            ),
            const SizedBox(width: 4),
            Icon(
              LucideIcons.chevronDown,
              size: 16,
              color: context.mutedForeground,
            ),
          ],
        ),
      ),
    );
  }
}

/// "Bahasa": the three print languages split the row evenly, as in the
/// market's filter sheet.
class _LanguageSection extends ConsumerWidget {
  const _LanguageSection({required this.selected, required this.onToggle});

  final Set<CardLanguage> selected;
  final ValueChanged<CardLanguage> onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Bahasa',
            style: AppTypography.captionSemibold(context.appColors.onSurface),
          ),
          const SizedBox(height: 8),
          // Four to a row: Pokémon's four languages fill one, and the other
          // games' catalogs wrap onto the next rather than squeezing it.
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 6.0;
              final width = (constraints.maxWidth - gap * 3) / 4;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final language in watchCatalogLanguages(ref))
                    SizedBox(
                      width: width,
                      child: LanguageFilterChip(
                        language: language,
                        active: selected.contains(language),
                        onTap: () => onToggle(language),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ChipSection<T> extends StatelessWidget {
  const _ChipSection({
    required this.label,
    required this.options,
    required this.selected,
    required this.labelOf,
    required this.onToggle,
    this.iconOf,
  });

  final String label;
  final List<T> options;
  final Set<T> selected;
  final String Function(T) labelOf;
  final Widget Function(T)? iconOf;
  final ValueChanged<T> onToggle;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTypography.overline(context.mutedForeground)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in options)
                _Chip(
                  label: labelOf(option),
                  icon: iconOf?.call(option),
                  selected: selected.contains(option),
                  onTap: () => onToggle(option),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final Widget? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.full),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? colors.primary : colors.secondary,
          borderRadius: BorderRadius.circular(AppRadius.full),
          border: Border.all(
            color: selected ? colors.primary : context.borderColor,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[icon!, const SizedBox(width: 6)],
            Text(
              label,
              style: AppTypography.caption(
                selected ? colors.onPrimary : colors.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

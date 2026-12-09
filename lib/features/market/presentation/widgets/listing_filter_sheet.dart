import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/catalog/catalog_filter_repository.dart';
import '../../../../core/catalog/game_filters.dart';
import '../../../../core/catalog/tcg_games.dart';
import '../../../../core/catalog/tcg_preference.dart';
import '../../../../core/providers/auth_provider.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../shared/utils/card_filtering.dart';
import '../../../../shared/widgets/condition_grade_picker.dart';
import '../../../../shared/models/card_model.dart';
import '../../../../shared/widgets/wishlist_heart.dart';
import '../../usecase/market_notifier.dart';

/// Presents a market sheet the way `components/ui/sheet.tsx` does on web —
/// bottom-anchored, rounded, over the bottom nav (the root navigator, since a
/// sheet mounted on the shell branch would be clipped by it) and capped at
/// three quarters of the screen.
Future<void> showListingSheet(BuildContext context, Widget sheet) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: Theme.of(context).cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
    ),
    builder: (_) => sheet,
  );
}

/// The chrome shared by both market sheets — web's bottom `Sheet`: a drag
/// handle, a titled header with a close button, a scrolling body, and an
/// optional pinned footer.
class ListingSheet extends StatelessWidget {
  const ListingSheet({required this.title, required this.child, this.footer});

  final String title;
  final Widget child;
  final Widget? footer;

  /// Three quarters of the screen: enough room for the filter sections while
  /// the listings behind stay in view.
  static const _maxHeightFactor = 0.75;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * _maxHeightFactor,
      ),
      child: Padding(
        // Keeps the price fields above the keyboard rather than under it.
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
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
                padding: const EdgeInsets.fromLTRB(20, 6, 10, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: AppTypography.bodySemibold(colors.onSurface),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(LucideIcons.x, size: 16),
                      color: context.mutedForeground,
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Tutup',
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                color: context.borderColor.withValues(alpha: 0.6),
              ),
              Flexible(child: child),
              if (footer != null) footer!,
            ],
          ),
        ),
      ),
    );
  }
}

/// Web's `TRAINER_SUBTYPE_ORDER` — the subtypes it lists first, spelled as
/// the catalog spells them.
const _trainerSubtypeOrder = ['Item', 'Supporter', 'Stadium', 'Pokémon Tool'];

/// Ports the mobile form of `StorefrontFilterRail` — the `embedded`,
/// `hideSort` rail web drops into its bottom sheet: "Hanya wishlist", a
/// "Filter khusus" section per TCG the preference shows, the condition
/// grade pills, the cities, the price range and "Produk".
///
/// Which TCGs show at all is the TCG menu's job, not this sheet's: each
/// section only narrows its own game's cards.
///
/// Unlike the web rail, which pushes every tick straight into the URL, the
/// sheet edits a draft and commits it on "Terapkan": the feed it filters is
/// behind the sheet, so applying live would just refetch out of sight.
class ListingFilterSheet extends ConsumerStatefulWidget {
  const ListingFilterSheet({
    super.key,
    required this.initial,
    this.approximateCounts = false,
    required this.facets,
    required this.onApply,
    this.showWishlist = false,
    this.showHideBulk = false,
    this.sortOptions = const [],
    this.initialSort = MarketSort.createdDesc,
    this.everyTcg = false,
    this.scopeOverride,
  });

  /// The filters in force when the sheet opens; it edits a copy.
  final MarketFilters initial;

  /// Where the option lists and counts come from — the whole market's, or
  /// one store's. Watched, since they arrive a moment after the sheet does.
  final ProviderListenable<AsyncValue<MarketFacets>> facets;

  /// Whether [facets] are snapshot counts that ignore the filters in force.
  final bool approximateCounts;

  /// Called with the draft on "Terapkan", and the chosen sort when the sheet
  /// carries one.
  final void Function(MarketFilters filters, MarketSort sort) onApply;

  /// "Hanya wishlist", for a signed-in buyer.
  final bool showWishlist;

  /// "Exclude bulk", on the market's sheet.
  final bool showHideBulk;

  /// "Urutkan" as the sheet's first section, for a page with no sort button
  /// of its own. Empty hides it.
  final List<MarketSort> sortOptions;
  final MarketSort initialSort;

  /// A section for every TCG rather than the ones the preference shows: a
  /// storefront's, whose grid holds every TCG's listings.
  final bool everyTcg;
  final CatalogScope? scopeOverride;

  @override
  ConsumerState<ListingFilterSheet> createState() => _ListingFilterSheetState();
}

class _ListingFilterSheetState extends ConsumerState<ListingFilterSheet> {
  late MarketFilters _draft;
  late MarketSort _sort = widget.initialSort;
  late final TextEditingController _minPriceController;
  late final TextEditingController _maxPriceController;

  @override
  void initState() {
    super.initState();
    _draft = widget.initial;
    _minPriceController = TextEditingController(
      text: _draft.minPrice?.toString() ?? '',
    );
    _maxPriceController = TextEditingController(
      text: _draft.maxPrice?.toString() ?? '',
    );
    // Reset only shows while something is on, and a typed price counts.
    _minPriceController.addListener(_onPriceChanged);
    _maxPriceController.addListener(_onPriceChanged);
  }

  @override
  void dispose() {
    _minPriceController.dispose();
    _maxPriceController.dispose();
    super.dispose();
  }

  void _onPriceChanged() => setState(() {});

  bool get _hasActiveFilters =>
      _draft.activeCount > 0 ||
      _minPriceController.text.isNotEmpty ||
      _maxPriceController.text.isNotEmpty;

  Set<T> _toggled<T>(Set<T> current, T value) {
    final next = {...current};
    if (!next.add(value)) next.remove(value);
    return next;
  }

  void _reset() {
    setState(() {
      _draft = const MarketFilters();
      _minPriceController.clear();
      _maxPriceController.clear();
    });
  }

  void _apply() {
    final min = int.tryParse(_minPriceController.text.trim());
    final max = int.tryParse(_maxPriceController.text.trim());
    widget.onApply(
      _draft.copyWith(minPrice: () => min, maxPrice: () => max),
      _sort,
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final facetsAsync = ref.watch(widget.facets);
    final facets = facetsAsync.valueOrNull;
    final general = facets?.general ?? ListingFacets.empty;
    // No wishlist to filter by while signed out, so web hides the control
    // rather than offering one that cannot work.
    final signedIn = ref.watch(authProvider).valueOrNull != null;
    final view = ref.watch(tcgPreferenceProvider);
    final scope =
        widget.scopeOverride ??
        (widget.everyTcg ? CatalogScope.all : ref.watch(catalogScopeProvider));
    final shownGames = {
      for (final c in view.catalogs)
        if (scope?.codes == null || scope!.codes!.contains(c.raw)) c.game,
    };
    final games = [
      for (final game in shownGames)
        if (facets == null || facets.byGame.containsKey(game)) game,
    ];

    return ListingSheet(
      title: 'Filter',
      footer: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _apply,
            child: const Text('Terapkan'),
          ),
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        children: [
          if (_hasActiveFilters)
            Align(
              alignment: Alignment.centerRight,
              child: _TextAction(label: 'Reset', onTap: _reset),
            ),
          if (widget.sortOptions.isNotEmpty)
            _FilterSection(
              label: 'Urutkan',
              children: [
                for (final sort in widget.sortOptions)
                  _FilterCheckRow(
                    label: sort.labelId,
                    checked: _sort == sort,
                    onTap: () => setState(() => _sort = sort),
                  ),
              ],
            ),
          if (signedIn && widget.showWishlist)
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: _WishlistToggle(
                active: _draft.wishlistOnly,
                onTap: () => setState(
                  () => _draft = _draft.copyWith(
                    wishlistOnly: !_draft.wishlistOnly,
                  ),
                ),
              ),
            ),
          if (widget.showHideBulk)
            _FilterSection(
              label: 'Feed',
              children: [
                _FilterCheckRow(
                  key: const ValueKey('filter-hide-bulk'),
                  label: 'Exclude bulk',
                  checked: _draft.hideBulk,
                  onTap: () => setState(
                    () => _draft = _draft.copyWith(hideBulk: !_draft.hideBulk),
                  ),
                ),
                const _BulkRaritiesNote(),
              ],
            ),
          for (final game in games)
            GameMarketFilterSection(
              key: ValueKey('game-$game'),
              game: game,
              group: _draft.group(game),
              facets: facets?.byGame[game],
              options: ref.watch(
                gameFilterOptionsProvider((
                  game: game,
                  scope: scope ?? CatalogScope.all,
                )),
              ),
              multiGame: facets?.multiGame ?? false,
              onChanged: (group) =>
                  setState(() => _draft = _draft.withGroup(game, group)),
            ),
          _FilterSection(
            label: 'Kondisi',
            children: [
              ConditionGradePicker.multi(
                selected: _draft.conditions,
                facetCounts: general.conditions.countsByValue,
                onToggled: (condition) => setState(
                  () => _draft = _draft.copyWith(
                    conditions: _toggled(_draft.conditions, condition),
                  ),
                ),
              ),
            ],
          ),
          // Web hides Lokasi when every listing sits in one city — a filter
          // that cannot narrow anything.
          if (general.cities.length > 1)
            _FacetCheckGroup(
              label: 'Lokasi',
              options: general.cities,
              preview: general.cities.take(marketFacetPreviewCount).toList(),
              selected: _draft.cities,
              onToggle: (city) => setState(
                () => _draft = _draft.copyWith(
                  cities: _toggled(_draft.cities, city),
                ),
              ),
            ),
          _FilterSection(
            label: 'Harga (IDR)',
            children: [
              _PriceField(controller: _minPriceController, hint: 'Rp Terendah'),
              const SizedBox(height: 8),
              _PriceField(
                controller: _maxPriceController,
                hint: 'Rp Tertinggi',
              ),
            ],
          ),
          // Only a server that counts per game can narrow by product kind.
          if (facets?.multiGame ?? false)
            _FilterSection(
              label: 'Produk',
              children: [
                _PickerField(
                  label: 'Produk',
                  value: _draft.productKind,
                  options: [
                    for (final entry in marketProductKinds.entries)
                      (value: entry.key, label: entry.value),
                  ],
                  onChanged: (value) => setState(
                    () => _draft = _draft.copyWith(productKind: () => value),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// One game's "Filter khusus" section — web's `MarketGameFilterSection`:
/// its expansion, its own single-pick facets (Marvel's colors, Riftbound's
/// domains), its card types with Trainer's subtypes nested under a
/// tri-state parent, and its rarities, each with the game's own counts.
class GameMarketFilterSection extends StatelessWidget {
  const GameMarketFilterSection({
    super.key,
    required this.game,
    required this.group,
    required this.facets,
    required this.options,
    required this.multiGame,
    required this.onChanged,
  });

  final String game;
  final MarketGameGroup group;

  /// Null while the counts load.
  final ListingFacets? facets;
  final AsyncValue<GameFilterOptions> options;

  /// Whether the server takes this game's own facets (colors, domains).
  final bool multiGame;
  final ValueChanged<MarketGameGroup> onChanged;

  bool get _isPokemon => game == CardLanguage.pokemonGame;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loaded = options.valueOrNull;
    final definitions = [
      if (multiGame)
        for (final key in marketGameFacetKeys)
          if (loaded?.definition(key) case final definition?) definition,
    ];
    final categories = _categoryOptions();
    final subtypes = _subtypeOptions();
    final trainerSelected = group.categories.contains(marketTrainerType);
    final everySubtype = trainerSelected && group.trainerSubtypes.isEmpty;
    final trainerAll =
        everySubtype ||
        (trainerSelected &&
            subtypes.isNotEmpty &&
            subtypes.every(group.trainerSubtypes.contains));
    final rarities = _rarityOptions();

    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      decoration: BoxDecoration(
        border: Border.all(color: context.borderColor),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Filter khusus ${TcgGame.shortName(game)}',
                    style: AppTypography.bodySemibold(colors.onSurface),
                  ),
                ),
                if (group.isActive)
                  _TextAction(
                    label: 'Reset',
                    primary: true,
                    onTap: () => onChanged(MarketGameGroup.empty),
                  ),
              ],
            ),
          ),
          _FilterSection(
            label: 'Ekspansi',
            children: [
              _PickerField(
                label: 'Ekspansi',
                value: group.expansion,
                loading: loaded == null && options.isLoading,
                options: [
                  for (final expansion in loaded?.expansions ?? const [])
                    (
                      value: expansion.code.toLowerCase(),
                      label: expansion.name,
                    ),
                ],
                onChanged: (value) =>
                    onChanged(group.copyWith(expansion: () => value)),
              ),
            ],
          ),
          for (final definition in definitions)
            _FilterSection(
              label: definition.label,
              children: [
                _PickerField(
                  label: definition.label,
                  value: group.facets[definition.key]?.firstOrNull,
                  options: [
                    for (final option in definition.options)
                      (value: option.value, label: option.label),
                  ],
                  onChanged: (value) => onChanged(
                    group.copyWith(
                      facets: {
                        ...group.facets,
                        definition.key: {?value},
                      },
                    ),
                  ),
                ),
              ],
            ),
          if (facets == null)
            const Padding(
              padding: EdgeInsets.only(bottom: 20),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          // Only the types this game's listings hold, in web's order —
          // `sortedCategoryFacets`. A type with nothing behind it could only
          // empty the grid.
          if (categories.isNotEmpty)
            _FilterSection(
              label: 'Tipe Kartu',
              children: [
                for (final category in categories) ...[
                  if (category.value == marketTrainerType)
                    _FilterCheckRow(
                      label: _categoryLabel(category.value),
                      checked: trainerAll,
                      mixed: trainerSelected && !trainerAll,
                      count: category.count,
                      onTap: () => _setTrainer(!trainerAll, const {}),
                    )
                  else
                    _FilterCheckRow(
                      label: _categoryLabel(category.value),
                      checked: group.categories.contains(category.value),
                      count: category.count,
                      onTap: () => _toggleCategory(category.value),
                    ),
                  if (category.value == marketTrainerType &&
                      subtypes.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(
                        left: 16,
                        top: 4,
                        bottom: 4,
                      ),
                      child: Container(
                        padding: const EdgeInsets.only(left: 12),
                        decoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(color: context.borderColor),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final subtype in subtypes)
                              _FilterCheckRow(
                                label: subtype,
                                checked:
                                    everySubtype ||
                                    group.trainerSubtypes.contains(subtype),
                                count: facets?.trainerSubtypes.countOf(subtype),
                                onTap: () => _toggleSubtype(
                                  subtype,
                                  subtypes,
                                  everySubtype,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ),
          _FacetCheckGroup(
            label: 'Rarity',
            options: rarities,
            preview: _rarityPreview(rarities),
            selected: group.rarities,
            onToggle: (rarity) {
              final next = {...group.rarities};
              if (!next.add(rarity)) next.remove(rarity);
              onChanged(group.copyWith(rarities: next));
            },
          ),
        ],
      ),
    );
  }

  String _categoryLabel(String value) =>
      _isPokemon ? (marketCardTypeLabels[value] ?? value) : value;

  void _toggleCategory(String category) {
    final next = {...group.categories};
    if (!next.add(category)) next.remove(category);
    // Dropping Trainer drops the subtypes hanging off it.
    onChanged(
      group.copyWith(
        categories: next,
        trainerSubtypes: next.contains(marketTrainerType)
            ? group.trainerSubtypes
            : const {},
      ),
    );
  }

  /// Web's `applyTrainerSelection`: Trainer on with [subtypes] (empty for
  /// all of them), or off with none.
  void _setTrainer(bool on, Set<String> subtypes) {
    final without = {...group.categories}..remove(marketTrainerType);
    onChanged(
      group.copyWith(
        categories: on ? {...without, marketTrainerType} : without,
        trainerSubtypes: on ? subtypes : const {},
      ),
    );
  }

  /// Web's `changeSubtypes`: every subtype ticked is the same as Trainer
  /// alone, and none ticked turns Trainer off.
  void _toggleSubtype(String subtype, List<String> all, bool everySubtype) {
    final checked = everySubtype ? all.toSet() : {...group.trainerSubtypes};
    if (!checked.add(subtype)) checked.remove(subtype);
    final coversAll = all.every(checked.contains);
    _setTrainer(checked.isNotEmpty, coversAll ? const {} : checked);
  }

  /// Pokémon's types in web's order; another game's by how many listings
  /// carry each.
  List<FacetItem> _categoryOptions() {
    final items = facets?.categories ?? const <FacetItem>[];
    if (!_isPokemon) return [...items]..sort((a, b) => b.count - a.count);
    return [
      for (final type in marketCardTypes)
        ...items.where((f) => f.value == type),
      ...items.where((f) => !marketCardTypes.contains(f.value)),
    ];
  }

  List<String> _subtypeOptions() {
    final values = [
      for (final item in facets?.trainerSubtypes ?? const <FacetItem>[])
        item.value,
    ];
    return [
      for (final known in _trainerSubtypeOrder)
        if (values.contains(known)) known,
      ...values.where((v) => !_trainerSubtypeOrder.contains(v)),
    ];
  }

  /// Every rarity this game's listings hold, ranked as web ranks them.
  List<FacetItem> _rarityOptions() =>
      [...facets?.rarities ?? const <FacetItem>[]]
        ..sort((a, b) => rarityRank(a.value).compareTo(rarityRank(b.value)));

  /// What the group shows collapsed: the popular rarities it has, else the
  /// first few by rank.
  List<FacetItem> _rarityPreview(List<FacetItem> options) {
    final popular = [
      for (final rarity in marketPopularRarities)
        ...options.where((o) => o.value == rarity),
    ];
    return popular.isNotEmpty
        ? popular
        : options.take(marketFacetPreviewCount).toList();
  }
}

/// A small underlined text button — "Reset" on the sheet and a section.
class _TextAction extends StatelessWidget {
  const _TextAction({
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.xs),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text(
          label,
          style: primary
              ? AppTypography.captionSemibold(context.appColors.primary)
              : AppTypography.caption(
                  context.mutedForeground,
                ).copyWith(decoration: TextDecoration.underline),
        ),
      ),
    );
  }
}

typedef PickerOption = ({String value, String label});

/// Web's `SearchableSelect`: the choice, or "Semua", in a field that opens a
/// searchable list of the options.
class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.loading = false,
  });

  final String label;
  final String? value;
  final List<PickerOption> options;
  final ValueChanged<String?> onChanged;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    String? current;
    for (final option in options) {
      if (option.value == value) current = option.label;
    }
    current ??= value;
    final enabled = !loading && options.isNotEmpty;
    return InkWell(
      onTap: enabled
          ? () async {
              final picked = await showModalBottomSheet<_Picked>(
                context: context,
                isScrollControlled: true,
                useRootNavigator: true,
                backgroundColor: Theme.of(context).cardColor,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(AppRadius.xl),
                  ),
                ),
                builder: (_) => _PickerSheet(
                  title: label,
                  options: options,
                  selected: value,
                ),
              );
              if (picked != null) onChanged(picked.value);
            }
          : null,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          border: Border.all(color: context.borderColor),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                loading ? 'Memuat...' : (current ?? 'Semua'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: current == null
                    ? AppTypography.bodySm(context.mutedForeground)
                    : AppTypography.bodySm(colors.onSurface),
              ),
            ),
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

/// What the picker hands back: a value, or null for "Semua". Wrapped so a
/// dismissed sheet (no result at all) reads differently from "Semua".
class _Picked {
  const _Picked(this.value);
  final String? value;
}

class _PickerSheet extends StatefulWidget {
  const _PickerSheet({
    required this.title,
    required this.options,
    required this.selected,
  });

  final String title;
  final List<PickerOption> options;
  final String? selected;

  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final needle = _query.trim().toLowerCase();
    final matches = needle.isEmpty
        ? widget.options
        : [
            for (final option in widget.options)
              if (option.label.toLowerCase().contains(needle) ||
                  option.value.toLowerCase().contains(needle))
                option,
          ];
    return ListingSheet(
      title: widget.title,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.options.length > 8)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: TextField(
                autofocus: false,
                onChanged: (value) => setState(() => _query = value),
                style: AppTypography.bodySm(context.appColors.onSurface),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(LucideIcons.search, size: 16),
                  hintText: 'Cari ${widget.title.toLowerCase()}...',
                  hintStyle: AppTypography.bodySm(context.mutedForeground),
                ),
              ),
            ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              children: [
                if (needle.isEmpty)
                  _FilterCheckRow(
                    label: 'Semua',
                    checked: widget.selected == null,
                    onTap: () => Navigator.of(context).pop(const _Picked(null)),
                  ),
                for (final option in matches)
                  _FilterCheckRow(
                    label: option.label,
                    checked: widget.selected == option.value,
                    onTap: () =>
                        Navigator.of(context).pop(_Picked(option.value)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A labelled block in the rail — `typo-caption` label over its controls,
/// with the rail's `space-y-5` gap between blocks.
/// Under "Exclude bulk": what it hides in each TCG, from the same list the
/// filter sends ([marketBulkRarities]), so the note can't drift from it.
class _BulkRaritiesNote extends StatelessWidget {
  const _BulkRaritiesNote();

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.caption(context.mutedForeground);
    final byGame = <String, List<String>>{};
    for (final entry in marketBulkRarities.entries) {
      // Marvel goes by two codes; one line for it.
      byGame.putIfAbsent(TcgGame.shortName(entry.key), () => entry.value);
    }
    return Padding(
      key: const ValueKey('filter-hide-bulk-note'),
      // Lined up with the row's label, past the checkbox.
      padding: const EdgeInsets.only(left: 32, top: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final MapEntry(key: game, value: rarities) in byGame.entries)
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$game: ',
                    style: style.copyWith(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(text: rarities.join(', ')),
                ],
              ),
              style: style,
            ),
          const SizedBox(height: 2),
          Text(
            'Juga kartu tanpa rarity. Produk sealed tetap tampil.',
            style: style,
          ),
        ],
      ),
    );
  }
}

class _FilterSection extends StatelessWidget {
  const _FilterSection({required this.label, required this.children});

  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 8),
            child: Text(
              label,
              style: AppTypography.captionSemibold(context.appColors.onSurface),
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

/// Web's `CheckboxFilterGroup` — a facet's options with their counts, cut to
/// a preview with a "Lihat selengkapnya" toggle when there are more.
class _FacetCheckGroup extends StatefulWidget {
  const _FacetCheckGroup({
    required this.label,
    required this.options,
    required this.preview,
    required this.selected,
    required this.onToggle,
  });

  final String label;
  final List<FacetItem> options;
  final List<FacetItem> preview;
  final Set<String> selected;
  final ValueChanged<String> onToggle;

  @override
  State<_FacetCheckGroup> createState() => _FacetCheckGroupState();
}

class _FacetCheckGroupState extends State<_FacetCheckGroup> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    if (widget.options.isEmpty) return const SizedBox.shrink();

    final hasMore = widget.options.length > widget.preview.length;
    // A selected option hidden inside the collapsed tail would look like it
    // had been dropped, so the group opens itself around it.
    final visible = _expanded || !hasMore
        ? widget.options
        : [
            ...widget.preview,
            ...widget.options.where(
              (o) =>
                  widget.selected.contains(o.value) &&
                  !widget.preview.any((p) => p.value == o.value),
            ),
          ];

    return _FilterSection(
      label: widget.label,
      children: [
        for (final option in visible)
          _FilterCheckRow(
            label: option.value,
            checked: widget.selected.contains(option.value),
            count: option.count > 0 ? option.count : null,
            onTap: () => widget.onToggle(option.value),
          ),
        if (hasMore)
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(AppRadius.xs),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    size: 12,
                    color: context.appColors.primary,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    _expanded ? 'Lebih sedikit' : 'Lihat selengkapnya',
                    style: AppTypography.caption(context.appColors.primary),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// One checkbox row of the rail: a small box, the label — solid once ticked — and the facet count trailing it.
class _FilterCheckRow extends StatelessWidget {
  const _FilterCheckRow({
    super.key,
    required this.label,
    required this.checked,
    required this.onTap,
    this.count,
    this.mixed = false,
  });

  final String label;
  final bool checked;
  final VoidCallback onTap;

  /// How many listings carry this option, when the facets know.
  final int? count;

  /// Web's `TriStateCheckbox` — some, but not all, of the row's children are
  /// selected.
  final bool mixed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.xs),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: Checkbox(
                value: mixed ? null : checked,
                tristate: mixed,
                onChanged: (_) => onTap(),
                activeColor: colors.primary,
                side: BorderSide(color: context.borderColor, width: 1.5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4),
                ),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: checked || mixed
                    ? AppTypography.captionSemibold(colors.onSurface)
                    : AppTypography.caption(context.mutedForeground),
              ),
            ),
            if (count != null)
              Text(
                '$count',
                style: AppTypography.caption(
                  context.mutedForeground.withValues(alpha: 0.6),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Web's "Hanya wishlist" pill above the rail — a filled toggle rather than a
/// checkbox, since it is the one filter people flip on and off repeatedly.
class _WishlistToggle extends StatelessWidget {
  const _WishlistToggle({required this.active, required this.onTap});

  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final foreground = active ? colors.onPrimary : context.mutedForeground;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.full),
      child: Container(
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? colors.primary : colors.secondary,
          border: Border.all(
            color: active ? colors.primary : context.borderColor,
          ),
          borderRadius: BorderRadius.circular(AppRadius.full),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            WishlistHeart(active: active, size: 16, color: foreground),
            const SizedBox(width: 6),
            Text(
              'Hanya wishlist',
              style: AppTypography.captionSemibold(foreground),
            ),
          ],
        ),
      ),
    );
  }
}

class _PriceField extends StatelessWidget {
  const _PriceField({required this.controller, required this.hint});

  final TextEditingController controller;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      style: AppTypography.bodySm(context.appColors.onSurface),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: AppTypography.bodySm(context.mutedForeground),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
      ),
    );
  }
}

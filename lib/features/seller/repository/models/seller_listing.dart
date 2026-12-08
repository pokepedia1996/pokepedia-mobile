import '../../../../core/utils/image_url.dart';
import '../../../../shared/models/card_condition.dart';
import '../../../../shared/models/card_model.dart';

/// Which slice of the seller's listings is on screen — the same three the
/// web uses (`features/seller/utils/listing-buckets.ts`, mirrored in
/// `get_seller_listings_page`).
///
/// Two rules that aren't obvious from `status` alone:
/// archiving is a timestamp (`archived_at`), not a status, so an archived
/// listing keeps whatever status it had and every other bucket has to
/// exclude it; and an *open* listing past its `expires_at` counts as
/// inactive, not active — it isn't buyable, whatever the column says.
enum SellerListingBucket {
  active('Aktif', 'Kelola listing yang sedang aktif di market dan orderbook.'),
  inactive(
    'Inaktif',
    'Listing yang terjual, kedaluwarsa, atau kehabisan stok.',
  ),
  archived(
    'Arsip',
    'Listing yang kamu arsipkan. Bisa dikembalikan kapan saja.',
  ),
  draft('Draft', 'Draft yang belum dipasang ke market.'),
  preferences('Preferensi', 'Pengaturan bawaan untuk listing barumu.');

  const SellerListingBucket(this.label, this.description);

  final String label;

  /// The line web prints under "Kelola Listing" for this tab.
  final String description;

  bool get isArchived => this == SellerListingBucket.archived;

  /// The `p_bucket` value `get_seller_listings_page` takes, and the key
  /// `get_seller_listing_tab_counts` answers under. Null for the two tabs
  /// that don't read `listings`.
  String? get rpcValue => switch (this) {
    SellerListingBucket.active => 'active',
    SellerListingBucket.inactive => 'inactive',
    SellerListingBucket.archived => 'archive',
    SellerListingBucket.draft => 'draft',
    SellerListingBucket.preferences => null,
  };

  /// The three that read `listings`. Draft reads `listing_drafts` and
  /// Preferensi reads no list at all.
  bool get isListingBucket =>
      this == SellerListingBucket.active ||
      this == SellerListingBucket.inactive ||
      this == SellerListingBucket.archived;
}

/// One of the seller's own listings, with the fields their product list acts
/// on. Distinct from [CardModel]-carrying `ListingModel` used on the buyer
/// side: this is the row as its owner sees it, including the counters and
/// toggles a buyer never gets.
class SellerListing {
  const SellerListing({
    this.id,
    required this.slug,
    required this.card,
    required this.price,
    required this.condition,
    required this.quantity,
    required this.qtyLocked,
    required this.status,
    required this.acceptsOffers,
    required this.autoRelist,
    required this.viewCount,
    required this.createdAt,
    this.archivedAt,
    this.expiresAt,
    this.photoUrls = const [],
    this.isCustom = false,
  });

  /// Absent from `get_seller_listings_page` rows, which key on [slug].
  final int? id;

  /// `listings.slug` is a uuid, and it's what every seller RPC takes.
  final String slug;

  final CardModel card;
  final int price;
  final CardCondition condition;
  final int quantity;
  final int qtyLocked;
  final String status;
  final bool acceptsOffers;
  final bool autoRelist;
  final int viewCount;
  final DateTime? createdAt;

  /// Set means archived, whatever [status] says.
  final DateTime? archivedAt;
  final DateTime? expiresAt;

  /// The seller's own photos of this copy. Web badges the thumbnail with
  /// how many there are, because a graded listing needs at least one.
  final List<String> photoUrls;

  /// A custom listing (`kind = 'custom'`): the seller's own title and photos
  /// rather than a catalog card. [card] is then a stand-in carrying the
  /// title and the cover photo, and the listing has no condition.
  final bool isCustom;

  bool get isArchived => archivedAt != null;

  /// What the whole row is worth at the asking price — web's value column.
  int get totalValue => price * quantity;

  /// What a buyer could still take.
  int get available => quantity - qtyLocked;

  bool get isOutOfStock => available <= 0;

  /// Open, but past its expiry — web counts this as inactive.
  bool get isExpired =>
      expiresAt != null && !expiresAt!.isAfter(DateTime.now());

  /// Price and quantity can be changed in place (`update_order_self`):
  /// on the market, not archived, not past its expiry.
  bool get isEditable => !isArchived && status == 'open' && !isExpired;

  /// Sold out or expired: `restock_listing` puts it back on the market with
  /// a fresh quantity. The same states that function accepts.
  bool get canRestock =>
      !isArchived &&
      (status == 'matched' ||
          status == 'expired' ||
          (status == 'open' && isExpired));

  /// The bucket this row belongs to, by the same predicates the server uses
  /// (`listing-buckets.ts` / `get_seller_listings_page`).
  SellerListingBucket get bucket {
    if (isArchived) return SellerListingBucket.archived;
    if (status == 'open' && !isExpired) return SellerListingBucket.active;
    return SellerListingBucket.inactive;
  }

  /// Reads a `get_seller_listings_page` row, whose card fields sit flat
  /// beside the listing's (`card_id`, `card_name`, ...), or a `listings` row
  /// with its card embedded under `cards`.
  factory SellerListing.fromRow(Map<String, dynamic> row) {
    final isCustom = row['kind'] == 'custom';
    return SellerListing(
      id: (row['id'] as num?)?.toInt(),
      slug: row['slug'] as String? ?? '',
      isCustom: isCustom,
      // A custom row has no card behind it: without this it read as
      // "Kartu #0" with no picture and an NM badge.
      card: isCustom
          ? CardModel.customFromRow(row)
          : CardModel.fromRow(
              row['cards'] as Map<String, dynamic>? ?? _flatCard(row),
            ),
      price: (row['price'] as num?)?.toInt() ?? 0,
      condition: CardConditionX.fromRaw(row['condition'] as String? ?? 'NM'),
      quantity: (row['quantity'] as num?)?.toInt() ?? 0,
      qtyLocked: (row['qty_locked'] as num?)?.toInt() ?? 0,
      status: row['status'] as String? ?? 'open',
      acceptsOffers: row['accepts_offers'] as bool? ?? false,
      autoRelist: row['auto_relist'] as bool? ?? false,
      viewCount: (row['view_count'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
      archivedAt: DateTime.tryParse(row['archived_at'] as String? ?? ''),
      expiresAt: DateTime.tryParse(row['expires_at'] as String? ?? ''),
      photoUrls: ((row['photo_urls'] as List?) ?? const [])
          .map((url) => proxyImageUrl(url as String?))
          .whereType<String>()
          .toList(),
    );
  }

  /// The card columns of a page row, renamed to the catalog's own so
  /// [CardModel.fromRow] reads them. Web falls back to `Kartu #<id>` for a
  /// missing name the same way (`toSellerListing`).
  static Map<String, dynamic> _flatCard(Map<String, dynamic> row) {
    final cardId = (row['card_id'] as num?)?.toInt() ?? 0;
    return {
      'id': cardId,
      'name_id': row['card_name'] as String? ?? 'Kartu #$cardId',
      'expansion_code': row['expansion_code'],
      'collector_number': row['collector_number'],
      'rarity': row['rarity'],
      'image_url': row['image_url'],
      'language': row['language'],
      'variant': row['variant'],
    };
  }
}

/// One page of `get_seller_listings_page`: the rows on it, and the totals
/// across the whole filtered bucket that web prints above its table.
class SellerListingsPage {
  const SellerListingsPage({
    this.rows = const [],
    this.totalCount = 0,
    this.totalValue = 0,
    this.totalQty = 0,
    this.offersCount = 0,
  });

  /// Mirrors web's `fetchSellerListingsPage`: a row that won't parse is
  /// dropped rather than failing the page around it.
  factory SellerListingsPage.fromJson(Map<String, dynamic> json) {
    int count(String key) => (json[key] as num?)?.toInt() ?? 0;
    final rows = <SellerListing>[];
    for (final raw in (json['rows'] as List?) ?? const []) {
      if (raw is! Map<String, dynamic>) continue;
      try {
        rows.add(SellerListing.fromRow(raw));
      } on Object {
        continue;
      }
    }
    return SellerListingsPage(
      rows: rows,
      totalCount: count('total_count'),
      totalValue: count('total_value'),
      totalQty: count('total_qty'),
      offersCount: count('offers_count'),
    );
  }

  final List<SellerListing> rows;
  final int totalCount;
  final int totalValue;
  final int totalQty;

  /// How many listings in the bucket hold a live offer.
  final int offersCount;
}

/// Reads `get_seller_listing_tab_counts`, keyed by tab. A missing or
/// non-numeric key counts as zero, as web's `fetchSellerListingTabCounts`.
Map<SellerListingBucket, int> parseSellerTabCounts(Object? json) {
  final raw = json is Map ? json : const {};
  return {
    for (final bucket in SellerListingBucket.values)
      if (bucket.rpcValue case final key?)
        bucket: raw[key] is num ? (raw[key] as num).toInt() : 0,
  };
}

/// A listing the seller started but hasn't posted — `listing_drafts`, which
/// is own-row CRUD so the app reads and deletes it directly.
class SellerDraft {
  const SellerDraft({
    required this.id,
    required this.card,
    required this.condition,
    required this.quantity,
    required this.photoCount,
    this.photoUrls = const [],
    this.price,
    this.updatedAt,
    this.autoRelist = false,
    this.acceptsOffers = false,
  });

  factory SellerDraft.fromRow(Map<String, dynamic> row) {
    return SellerDraft(
      id: (row['id'] as num).toInt(),
      card: CardModel.fromRow(row['cards'] as Map<String, dynamic>),
      condition: CardConditionX.fromRaw(row['condition'] as String? ?? 'NM'),
      quantity: (row['quantity'] as num?)?.toInt() ?? 1,
      photoCount: ((row['photo_urls'] as List?) ?? const []).length,
      photoUrls: [
        for (final url in (row['photo_urls'] as List?) ?? const [])
          if (url is String) url,
      ],
      price: (row['price'] as num?)?.toInt(),
      updatedAt: DateTime.tryParse(row['updated_at'] as String? ?? ''),
      autoRelist: row['auto_relist'] as bool? ?? false,
      acceptsOffers: row['accepts_offers'] as bool? ?? false,
    );
  }

  final int id;
  final CardModel card;
  final CardCondition condition;
  final int quantity;
  final int photoCount;

  /// The photos themselves, so the editor can show and remove them rather
  /// than only report a count.
  final List<String> photoUrls;

  /// Nullable in the table: a draft can exist before a price is decided.
  final int? price;
  final DateTime? updatedAt;

  /// The two switches the draft carries to the listing it becomes.
  ///
  /// They live on `listing_drafts` and always have — the app simply wasn't
  /// reading them, so a draft edited here lost whichever way they were set
  /// and fell back to the column defaults on posting.
  final bool autoRelist;
  final bool acceptsOffers;

  /// Whether the draft has everything a listing needs. A price is the only
  /// thing that can be missing: quantity and condition are `NOT NULL` with
  /// defaults, so a draft always has both.
  bool get isReady => price != null && price! > 0;

  /// The same draft against a re-read card — used to stamp the market price
  /// on after the catalog row has been through the price cache.
  SellerDraft withCard(CardModel next) => SellerDraft(
    id: id,
    card: next,
    condition: condition,
    quantity: quantity,
    photoCount: photoCount,
    photoUrls: photoUrls,
    price: price,
    updatedAt: updatedAt,
    autoRelist: autoRelist,
    acceptsOffers: acceptsOffers,
  );

  SellerDraft copyWith({
    int? quantity,
    int? price,
    bool clearPrice = false,
    bool? autoRelist,
    bool? acceptsOffers,
  }) {
    return SellerDraft(
      id: id,
      card: card,
      condition: condition,
      quantity: quantity ?? this.quantity,
      photoCount: photoCount,
      photoUrls: photoUrls,
      price: clearPrice ? null : (price ?? this.price),
      updatedAt: updatedAt,
      autoRelist: autoRelist ?? this.autoRelist,
      acceptsOffers: acceptsOffers ?? this.acceptsOffers,
    );
  }
}

/// Web's Preferensi tab — the defaults stamped onto a seller's new listings.
class ListingDefaults {
  const ListingDefaults({this.autoRelist = false, this.acceptsOffers = false});

  final bool autoRelist;
  final bool acceptsOffers;

  ListingDefaults copyWith({bool? autoRelist, bool? acceptsOffers}) =>
      ListingDefaults(
        autoRelist: autoRelist ?? this.autoRelist,
        acceptsOffers: acceptsOffers ?? this.acceptsOffers,
      );
}

/// The columns web's product tables order by (`SellerListingSortCol`).
enum ListingSortCol {
  name('cardName'),
  expansion('expansionCode'),
  number('collectorNumber'),
  condition('condition'),
  price('price'),
  quantity('quantity'),
  views('viewCount');

  const ListingSortCol(this.rpcValue);

  /// The `p_sort_col` whitelist entry in `get_seller_listings_page`.
  final String rpcValue;
}

/// Which column the table is ordered by, and which way.
class ListingSort {
  const ListingSort(this.col, {this.ascending = false});

  final ListingSortCol col;
  final bool ascending;

  /// Tapping the active column flips it; tapping another moves to it,
  /// descending, which is how web's `toggleSort` behaves.
  ListingSort toggled(ListingSortCol next) =>
      col == next ? ListingSort(col, ascending: !ascending) : ListingSort(next);

  /// `p_sort_dir` for `get_seller_listings_page`.
  String get rpcDirection => ascending ? 'asc' : 'desc';

  /// The same order applied to rows already in hand, for `ListingTable`.
  /// The product list itself is ordered server-side.
  List<SellerListing> apply(List<SellerListing> listings) {
    int compare(SellerListing a, SellerListing b) => switch (col) {
      ListingSortCol.name => a.card.name.toLowerCase().compareTo(
        b.card.name.toLowerCase(),
      ),
      ListingSortCol.expansion => a.card.expansionCode.compareTo(
        b.card.expansionCode,
      ),
      // Collector numbers are "079/101", not integers, so they sort as text
      // — padded, so #9 doesn't land after #10.
      ListingSortCol.number => _padded(
        a.card.collectorNumber,
      ).compareTo(_padded(b.card.collectorNumber)),
      // Enum declaration order is the grading order, best first.
      ListingSortCol.condition => a.condition.index.compareTo(
        b.condition.index,
      ),
      ListingSortCol.price => a.price.compareTo(b.price),
      ListingSortCol.quantity => a.quantity.compareTo(b.quantity),
      ListingSortCol.views => a.viewCount.compareTo(b.viewCount),
    };

    final sorted = [...listings]..sort(compare);
    return ascending ? sorted : sorted.reversed.toList();
  }

  static String _padded(String value) =>
      value.replaceAllMapped(RegExp(r'\d+'), (m) => m[0]!.padLeft(6, '0'));
}

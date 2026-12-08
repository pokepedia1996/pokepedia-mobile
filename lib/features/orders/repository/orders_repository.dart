import 'dart:math';
import '../../../core/utils/image_url.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/models/card_model.dart';
import '../../../shared/utils/postgrest_embed.dart';
import 'models/open_dispute.dart';
import 'models/order_model.dart';
import 'models/order_rating.dart';
import 'models/order_ref.dart';
import 'models/pending_checkout.dart';
import 'models/seller_order.dart';
import 'models/seller_order_detail.dart';
import '../../../core/network/pokepedia_api.dart';
import '../../../core/errors/user_message.dart';

/// The card columns [OrderItemModel] needs, matching what
/// `expansions_repository.dart` selects so both build the same [CardModel].
const _cardColumns =
    'id, name_id, expansion_code, collector_number, rarity, category, '
    'image_url, illustrator, regulation_mark, language, variant, details';

/// Data access for Orders + Disputes.
///
/// Everything here is reachable with the caller's own token: `orders_select_own`
/// (buyer or seller), `order_items_select_own`, `settlements_select`,
/// `shipments_select` and `disputes_party_read` all scope to the parties of
/// the order. Store names are the exception — `seller_profiles` is
/// self-select only — so those come from `get_store_identities`.
class OrdersRepository {
  OrdersRepository(this._client, this._api);

  final SupabaseClient _client;
  final PokepediaApi _api;

  String? get _uid => _client.auth.currentUser?.id;

  /// Kept on one line: PostgREST takes `select` as a query parameter.
  ///
  /// [koin] adds the buyer's Koin share of each settlement. Only the buyer
  /// asks for it: the seller's totals never include Koin, and leaving the
  /// columns out keeps them at 0 in the model.
  static String _orderColumns({required bool koin}) =>
      'id, slug, order_number, status, created_at, seller_id, buyer_id,'
      'order_items(id, slug, order_number, card_id, matched_quantity, match_price,'
      'status, created_at, title, photo_urls, cards($_cardColumns),'
      'settlements(condition, escrow_amount, shipping_cost, status,'
      'shipping_discount_idr, insurance_fee_idr,'
      '${koin ? 'koin_idr, koin_refunded_idr,' : ''}'
      'paid_at, payment_deadline, cancel_status, cancel_reason,'
      'carts(total_amount, gateway_fee, gateway_fee_charged)),'
      // Only an active dispute changes what the seller sees; the filter is
      // applied client-side because a settled one still has to be readable
      // from the order detail page.
      'disputes(slug, current_status)),'
      // Named FK, not a bare `shipments`: orders links to shipments twice
      // (`shipments.order_id` and `orders.shipment_id`), and PostgREST
      // refuses an ambiguous embed with PGRST201 rather than picking one.
      'shipments!shipments_order_id_fkey(tracking_number, courier,'
      'courier_code, status,'
      'shipped_at, delivered_at, shipment_deadline, biteship_order_id,'
      'courier_link,'
      'biteship_book_error, origin_collection_method, status_history)';

  /// The buyer's *detail* columns: [_orderColumns] plus where the parcel is
  /// going, which the detail page shows and the list has no room for.
  ///
  /// Separate from [_orderColumns] on purpose — the list fetches fifty orders
  /// and would be paying for seven destination columns it never draws.
  static const _buyerOrderDetailColumns =
      'id, slug, order_number, status, created_at, seller_id, buyer_id,'
      'order_items(id, slug, order_number, card_id, matched_quantity, match_price,'
      'status, created_at, title, photo_urls, cards($_cardColumns),'
      'settlements(slug, condition, escrow_amount, shipping_cost, status,'
      'shipping_discount_idr, insurance_fee_idr,'
      // What the buyer paid with Koin, and what a refund already returned.
      'koin_idr, koin_refunded_idr, partial_refund_amount,'
      'paid_at, released_at, payment_deadline, cancel_status, cancel_reason,'
      // The invoice lives on the checkout, not the settlement, so an unpaid
      // order can only offer "Bayar Sekarang" by reaching through `cart_id`.
      'carts(invoice_url, total_amount, gateway_fee, gateway_fee_charged)),'
      'disputes(slug, current_status, reason_category)),'
      // `slug` is what `/api/shipments/<slug>/report-lost` takes.
      'shipments!shipments_order_id_fkey(slug, tracking_number, courier,'
      'courier_code, status,'
      'shipped_at, delivered_at, shipment_deadline, biteship_order_id,'
      'courier_link,'
      'biteship_book_error, origin_collection_method, status_history,'
      'destination_contact_name, destination_contact_phone,'
      'destination_full_address, destination_district, destination_city,'
      'destination_province, destination_postal_code)';

  /// The caller's orders. As a buyer by default; [asSeller] flips it to the
  /// ones they're selling, which `orders_select_own` covers too — the policy
  /// is `buyer_id = auth.uid() OR seller_id = auth.uid()`.
  Future<List<OrderModel>> fetchOrders({
    int limit = 50,
    bool asSeller = false,
  }) async {
    final me = _uid;
    if (me == null) return const [];

    final rows =
        await _client
                .from('orders')
                .select(_orderColumns(koin: !asSeller))
                .eq(asSeller ? 'seller_id' : 'buyer_id', me)
                .order('created_at', ascending: false)
                .limit(limit)
            as List;
    if (rows.isEmpty) return const [];

    // Whoever is on the other side of the order: the shop when you bought,
    // the person when you sold.
    final counterpartyIds = rows
        .map(
          (r) =>
              (r as Map<String, dynamic>)[asSeller ? 'buyer_id' : 'seller_id']
                  as String?,
        )
        .whereType<String>()
        .toSet();
    final names = asSeller
        ? await _usernames(counterpartyIds)
        : await _sellerNames(counterpartyIds);
    // The card's header shows a store logo, an `@username` and a link, so
    // the identity is resolved alongside the name — two batched queries for
    // the whole page rather than one per row.
    final identities = asSeller
        ? const <String, _SellerIdentity>{}
        : await _sellerIdentities(counterpartyIds);

    return rows.map((r) {
      final row = r as Map<String, dynamic>;
      final counterparty = row[asSeller ? 'buyer_id' : 'seller_id'] as String?;
      final order = OrderModel.fromRow(
        row,
        storeName: names[counterparty] ?? (asSeller ? 'Pembeli' : 'Penjual'),
      );
      final identity = identities[counterparty];
      if (identity == null) return order;
      return order.withSeller(
        username: identity.username,
        avatarUrl: identity.avatarUrl,
        logoUrl: identity.logoUrl,
        slug: identity.slug,
      );
    }).toList();
  }

  /// Checkouts the buyer started against this seller's listings but hasn't
  /// paid for — web's "Menunggu pembayaran" tab.
  ///
  /// These aren't `orders` rows yet: the order is created when the payment
  /// lands, so they only exist as pending carts. `list_seller_pending_cart_items`
  /// is SECURITY DEFINER and scopes to `auth.uid()`, which is why the app
  /// can read them without seeing anyone else's cart.
  Future<List<PendingCheckout>> fetchPendingCheckouts() async {
    if (_uid == null) return const [];

    final rows = await _client.rpc('list_seller_pending_cart_items') as List;
    // One row per cart line; the seller thinks in checkouts, so they're
    // folded back together the way web's `groupByCheckout` does.
    final byCart = <int, List<Map<String, dynamic>>>{};
    for (final row in rows.cast<Map<String, dynamic>>()) {
      final cartId = (row['cart_id'] as num).toInt();
      byCart.putIfAbsent(cartId, () => []).add(row);
    }
    return byCart.values.map(PendingCheckout.fromRows).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  /// The buyer's own unpaid checkouts — what "Belum Bayar" actually is.
  ///
  /// There is no order until the webhook settles the payment, so an unpaid
  /// checkout lives in `carts` and nowhere else. `carts_select_own` scopes
  /// this to the caller, so it needs no server route.
  Future<List<PendingCheckout>> fetchMyPendingCheckouts({
    int limit = 20,
  }) async {
    final me = _uid;
    if (me == null) return const [];

    final rows =
        await _client
                .from('carts')
                .select(
                  'id, external_id, kind, status, total_amount, '
                  'invoice_amount, expires_at, created_at, invoice_url, '
                  'cart_snapshot',
                )
                .eq('user_id', me)
                .eq('status', 'pending')
                // An expired cart is not payable: the stock is already back
                // on sale, so offering it would be a dead end.
                .gt('expires_at', DateTime.now().toUtc().toIso8601String())
                .order('created_at', ascending: false)
                .limit(limit)
            as List;

    final checkouts = rows
        .cast<Map<String, dynamic>>()
        // Web leaves these out of its orders page: the deal waits in the
        // cart until checkout gives it an invoice.
        .where((row) => !isPreInvoiceDeal(row))
        .map(pendingCheckoutFromCart)
        .toList();

    return _enrichPendingCheckouts(checkouts);
  }

  /// Drops an unpaid checkout and puts its stock back on sale.
  ///
  /// Goes through `/api/carts/<externalId>/cancel` rather than writing
  /// `carts` directly: the route also expires the Xendit invoice, so a cart
  /// cancelled here cannot be paid from a payment page the buyer still has
  /// open on another device.
  Future<String?> cancelPendingCheckout(String externalId) async {
    try {
      await _api.post('/api/carts/$externalId/cancel', const {});
      return null;
    } on ApiException catch (e) {
      return userFacingError(e);
    }
  }

  /// Fills in what `cart_snapshot` has no room for.
  ///
  /// The snapshot stores `seller_id` and `ask_order_id` and nothing about the
  /// card beyond its name — no image, no card id — so the header and the
  /// thumbnail both have to be looked up. Web does the same two joins in
  /// `buildCheckoutEnrichment`; the difference is that it reads
  /// `seller_profiles` with a service client, which the app has no equivalent
  /// of, so the storefront comes through `get_store_identities` instead.
  ///
  /// Best-effort throughout: a checkout that cannot be decorated still pays,
  /// so a failed lookup leaves the plainer card rather than no card.
  Future<List<PendingCheckout>> _enrichPendingCheckouts(
    List<PendingCheckout> checkouts,
  ) async {
    if (checkouts.isEmpty) return checkouts;

    final sellerIds = <String>{
      for (final checkout in checkouts)
        if (checkout.sellerId != null) checkout.sellerId!,
    };
    final askIds = <int>{
      for (final checkout in checkouts)
        for (final item in checkout.items)
          if (item.askOrderId != null) item.askOrderId!,
    };
    // Bid lines carry the card id but no listing — web's `bidCardIds`.
    final bidCardIds = <int>{
      for (final checkout in checkouts)
        for (final item in checkout.items)
          if (item.askOrderId == null && item.cardId > 0) item.cardId,
    };

    Map<String, _SellerIdentity> sellers = const {};
    var artByAskId = <int, Map<String, dynamic>>{};
    var artByCardId = <int, Map<String, dynamic>>{};
    try {
      final results = await Future.wait([
        _sellerIdentities(sellerIds),
        _cardArtByAskId(askIds),
        _cardArtById(bidCardIds),
      ]);
      sellers = results[0] as Map<String, _SellerIdentity>;
      artByAskId = results[1] as Map<int, Map<String, dynamic>>;
      artByCardId = results[2] as Map<int, Map<String, dynamic>>;
    } catch (_) {
      return checkouts;
    }

    return [
      for (final checkout in checkouts)
        _decorate(
          checkout,
          sellers[checkout.sellerId],
          artByAskId,
          artByCardId,
        ),
    ];
  }

  PendingCheckout _decorate(
    PendingCheckout checkout,
    _SellerIdentity? seller,
    Map<int, Map<String, dynamic>> artByAskId,
    Map<int, Map<String, dynamic>> artByCardId,
  ) {
    final decorated = checkout.withItems([
      for (final item in checkout.items)
        () {
          final art = item.askOrderId == null
              ? artByCardId[item.cardId]
              : artByAskId[item.askOrderId];
          if (art == null) return item;
          return item.withCard(
            imageUrl: proxyImageUrl(art['image_url'] as String?),
            // The snapshot's name is what was shown at checkout; the catalog
            // is what the card is called now. They agree except after a
            // catalog correction, where the newer one is the honest label.
            cardName: art['name_id'] as String?,
            expansionCode: art['expansion_code'] as String?,
            collectorNumber: art['collector_number'] as String?,
          );
        }(),
    ]);

    if (seller == null) return decorated;
    return decorated.withSeller(
      storeName: seller.storeName,
      sellerUsername: seller.username,
      sellerImageUrl: seller.logoUrl ?? seller.avatarUrl,
    );
  }

  /// `cards.id` -> the fields a checkout line shows.
  Future<Map<int, Map<String, dynamic>>> _cardArtById(Set<int> cardIds) async {
    if (cardIds.isEmpty) return const {};
    final cards =
        await _client
                .from('cards')
                .select(
                  'id, name_id, image_url, collector_number, expansion_code',
                )
                .inFilter('id', cardIds.toList())
            as List;
    return {
      for (final row in cards.cast<Map<String, dynamic>>())
        (row['id'] as num).toInt(): row,
    };
  }

  /// `listings.id` -> the card it sells, with the fields the card needs.
  Future<Map<int, Map<String, dynamic>>> _cardArtByAskId(
    Set<int> askIds,
  ) async {
    if (askIds.isEmpty) return const {};

    final listings =
        (await _client
                    .from('listings')
                    .select('id, card_id, kind, title, photo_urls')
                    .inFilter('id', askIds.toList())
                as List)
            .cast<Map<String, dynamic>>();

    // A custom listing has no card: its title and first photo stand in.
    final customArt = <int, Map<String, dynamic>>{
      for (final row in listings)
        if (row['kind'] == 'custom')
          (row['id'] as num).toInt(): {
            'name_id': row['title'],
            'image_url': CardModel.customFromRow(row).imageUrl,
          },
    };
    final cardIdByAsk = <int, int>{
      for (final row in listings)
        if ((row['card_id'] as num?)?.toInt() case final cardId?)
          (row['id'] as num).toInt(): cardId,
    };

    final byCardId = await _cardArtById(cardIdByAsk.values.toSet());

    return {
      ...customArt,
      for (final entry in cardIdByAsk.entries)
        if (byCardId[entry.value] != null) entry.key: byCardId[entry.value]!,
    };
  }

  /// Store logo and slug from `get_store_identities`, username and avatar
  /// from `profiles` — the two halves of what web's `resolveSellerDisplay`
  /// needs, neither of which is readable off `seller_profiles` by a buyer.
  Future<Map<String, _SellerIdentity>> _sellerIdentities(
    Set<String> ids,
  ) async {
    if (ids.isEmpty) return const {};

    final stores = <String, Map<String, dynamic>>{};
    try {
      final rows =
          await _client.rpc(
                'get_store_identities',
                params: {'p_user_ids': ids.toList()},
              )
              as List;
      for (final row in rows.cast<Map<String, dynamic>>()) {
        stores[row['user_id'] as String] = row;
      }
    } on PostgrestException {
      // A missing storefront just means the username is what shows.
    }

    final profiles =
        await _client
                .from('profiles')
                .select('id, username, avatar_url')
                .inFilter('id', ids.toList())
            as List;

    return {
      for (final row in profiles.cast<Map<String, dynamic>>())
        row['id'] as String: _SellerIdentity(
          username: row['username'] as String?,
          avatarUrl: row['avatar_url'] as String?,
          logoUrl: stores[row['id']]?['store_logo_url'] as String?,
          slug: stores[row['id']]?['store_slug'] as String?,
          storeName: stores[row['id']]?['store_name'] as String?,
        ),
    };
  }

  /// Usernames by id, straight off `profiles` — world-readable, unlike
  /// `seller_profiles`.
  Future<Map<String, String>> _usernames(Set<String> ids) async {
    if (ids.isEmpty) return const {};
    final rows =
        await _client
                .from('profiles')
                .select('id, username')
                .inFilter('id', ids.toList())
            as List;
    return {
      for (final row in rows.cast<Map<String, dynamic>>())
        if ((row['username'] as String?)?.isNotEmpty ?? false)
          row['id'] as String: row['username'] as String,
    };
  }

  /// One order, by whatever an `/orders/<ref>` link carries — see
  /// [_orderRowByRef] for why that is more than one thing.
  Future<OrderModel?> fetchOrder(String ref) async {
    if (_uid == null) return null;

    final row = await _orderRowByRef(ref, _buyerOrderDetailColumns);
    if (row == null) return null;

    final sellerId = row['seller_id'] as String?;
    final ids = {if (sellerId != null) sellerId};
    // The detail page shows the same seller chip the list does — logo,
    // `@username`, and a tap through to the storefront. It used to fetch only
    // the store *name*, so the chip drew a chevron over an identity with no
    // slug in it and the tap went nowhere.
    final names = await _sellerNames(ids);
    final identities = await _sellerIdentities(ids);

    final order = OrderModel.fromRow(
      row,
      storeName: names[sellerId] ?? 'Penjual',
    );
    final identity = identities[sellerId];
    if (identity == null) return order;
    return order.withSeller(
      username: identity.username,
      avatarUrl: identity.avatarUrl,
      logoUrl: identity.logoUrl,
      slug: identity.slug,
    );
  }

  /// The rating the caller already left on [order], as its buyer or its
  /// seller, if any.
  ///
  /// Read across every item of the order: the rating is one per order but
  /// stored per item, and the automatic one lands on each item. A rating
  /// the user wrote wins over an automatic sibling, as web's order-feedback
  /// state does. `ratings_select_public` makes the rows readable, and
  /// `rater_id` scopes them to the caller's own.
  Future<OrderRating?> fetchMyRating(OrderModel order) async {
    final me = _uid;
    final itemIds = [
      for (final item in order.items)
        if (item.id case final id?) id,
    ];
    if (me == null || itemIds.isEmpty) return null;

    final rows = await _client
        .from('trade_ratings')
        .select(
          'id, feedback, comment, reply, reply_at, created_at, is_auto, '
          'order_item_id',
        )
        .inFilter('order_item_id', itemIds)
        .eq('rater_id', me);
    final ratings = [for (final row in rows) OrderRating.fromRow(row)];
    if (ratings.isEmpty) return null;
    return ratings.firstWhere((r) => !r.isAuto, orElse: () => ratings.first);
  }

  /// Ports `POST /api/feedback` — the route only resolves the item's slug to
  /// its id and calls `submit_feedback`, which the app can do directly.
  ///
  /// Returns null on success, or a message to show.
  Future<String?> submitRating({
    required int orderItemId,
    required FeedbackKind feedback,
    String? comment,
  }) async {
    try {
      final result = await _client.rpc(
        'submit_feedback',
        params: {
          'p_match_id': orderItemId,
          'p_feedback': feedback.raw,
          'p_comment': (comment?.trim().isEmpty ?? true)
              ? null
              : comment!.trim(),
        },
      );
      if (result is Map && result['ok'] == true) return null;
      final code = result is Map ? result['error'] as String? : null;
      return _feedbackErrorMessage(code);
    } on PostgrestException catch (e) {
      return userFacingError(e);
    }
  }

  /// Ports `FEEDBACK_ERROR_MESSAGES` — keyed by the codes `submit_feedback`
  /// actually returns.
  String _feedbackErrorMessage(String? code) => switch (code) {
    'forbidden' => 'Tidak diizinkan',
    'invalid_feedback_value' => 'Nilai penilaian tidak valid',
    'comment_too_long' => 'Komentar terlalu panjang (maksimum 500 karakter)',
    'match_not_found' => 'Transaksi tidak ditemukan',
    'match_not_completed' => 'Transaksi belum selesai',
    'seller_must_be_positive' =>
      'Penjual hanya dapat memberi penilaian positif',
    'window_expired' => 'Jendela penilaian sudah berakhir (60 hari)',
    'duplicate' => 'Kamu sudah memberi penilaian untuk transaksi ini',
    _ => 'Gagal mengirim penilaian',
  };

  /// The `orders` row a reference names, whichever kind of reference it is.
  ///
  /// The app addresses an order by `orders.slug`, but the website addresses
  /// the same screen by *match* — `order_items.slug`, or an order number from
  /// either table — and its notification triggers write all of those into
  /// `action_url`. A tapped notification therefore arrives holding an id this
  /// table has never heard of, which is what "Gagal memuat pesanan" was.
  ///
  /// Order matters: `orders` is tried first because that is what every link
  /// the app makes itself carries, so the common path stays one query. Both
  /// slug columns are `uuid`, so a reference is matched by shape rather than
  /// by trying it against every column — comparing a uuid column to
  /// `ord-260901-a7k3p` is an error, not a miss.
  Future<Map<String, dynamic>?> _orderRowByRef(
    String ref,
    String columns, {
    String? sellerId,
  }) async {
    final needle = ref.trim();
    final kind = classifyOrderRef(needle);
    if (kind == OrderRefKind.unknown) return null;
    final isUuid = kind == OrderRefKind.slug;

    PostgrestFilterBuilder<PostgrestList> scoped(
      PostgrestFilterBuilder<PostgrestList> query,
    ) => sellerId == null ? query : query.eq('seller_id', sellerId);

    final direct = await scoped(
      isUuid
          ? _client.from('orders').select(columns).eq('slug', needle)
          : _client
                .from('orders')
                .select(columns)
                .eq('order_number', needle.toLowerCase()),
    ).maybeSingle();
    if (direct != null) return direct;

    // Not the package — try the item. `order_items_select_own` scopes this to
    // the caller the same way, so a reference to somebody else's order still
    // resolves to nothing.
    final item =
        await (isUuid
                ? _client
                      .from('order_items')
                      .select('order_id')
                      .eq('slug', needle)
                : _client
                      .from('order_items')
                      .select('order_id')
                      .eq('order_number', needle.toLowerCase()))
            .limit(1)
            .maybeSingle();
    final orderId = (item?['order_id'] as num?)?.toInt();
    if (orderId == null) return null;

    return scoped(
      _client.from('orders').select(columns).eq('id', orderId),
    ).maybeSingle();
  }

  /// The seller's own columns for one order: the settlement's money and the
  /// shipping destination, neither of which the buyer's view needs.
  ///
  /// A superset of [_orderColumns] rather than an addition to it — the buyer
  /// list would be paying for joins it never reads.
  static const _sellerOrderColumns =
      'id, slug, order_number, status, created_at, seller_id, buyer_id,'
      'order_items(id, slug, order_number, card_id, matched_quantity, match_price,'
      'status, created_at, title, photo_urls, cards($_cardColumns),'
      'settlements(condition, escrow_amount, shipping_cost, status,'
      'paid_at, payment_deadline, cancel_status, cancel_reason,'
      'commission_amount, seller_net_amount, shipping_discount_idr,'
      'insurance_fee_idr,'
      // Which dispatch methods this order's courier supports, and who it is
      // — the shipment sheet offers pickup or a manual resi accordingly.
      // What the buyer picked and paid for — the seller's dispatch step has
      // to show it, or they can't tell which courier to hand the parcel to.
      'available_collection_method, courier_company, courier_service,'
      'courier_service_code, estimated_delivery_text,'
      'estimated_delivery_unit),'
      'disputes(slug, current_status)),'
      'shipments!shipments_order_id_fkey(slug, tracking_number, courier,'
      'courier_code, status,'
      'shipped_at, delivered_at, shipment_deadline, biteship_order_id,'
      'courier_link,'
      'biteship_book_error, origin_collection_method, status_history,'
      'destination_contact_name, destination_contact_phone,'
      'destination_full_address, destination_district, destination_city,'
      'destination_province, destination_postal_code)';

  /// One order as its seller — web's `/seller/orders/[matchId]`.
  ///
  /// Returns null when the row isn't this user's to sell: `orders_select_own`
  /// covers both sides, so a buyer opening a seller URL would otherwise get
  /// their own order back wearing the wrong screen.
  Future<SellerOrderDetail?> fetchSellerOrder(String ref) async {
    final me = _uid;
    if (me == null) return null;

    final row = await _orderRowByRef(ref, _sellerOrderColumns, sellerId: me);
    if (row == null) return null;

    final buyerId = row['buyer_id'] as String?;
    final usernames = await _usernames({if (buyerId != null) buyerId});
    final username = usernames[buyerId];

    return SellerOrderDetail.fromRow(
      row,
      order: OrderModel.fromRow(row, storeName: username ?? 'Pembeli'),
      buyerUsername: username,
    );
  }

  /// Store name per seller id, falling back to their username for a seller
  /// who hasn't set a shop up.
  Future<Map<String, String>> _sellerNames(Set<String> sellerIds) async {
    if (sellerIds.isEmpty) return const {};

    final names = <String, String>{};
    final identities =
        await _client.rpc(
              'get_store_identities',
              params: {'p_user_ids': sellerIds.toList()},
            )
            as List;
    for (final row in identities.cast<Map<String, dynamic>>()) {
      final name = row['store_name'] as String?;
      if (name != null && name.isNotEmpty) {
        names[row['user_id'] as String] = name;
      }
    }

    final missing = sellerIds.where((id) => !names.containsKey(id)).toList();
    if (missing.isNotEmpty) {
      final profiles =
          await _client
                  .from('profiles')
                  .select('id, username')
                  .inFilter('id', missing)
              as List;
      for (final row in profiles.cast<Map<String, dynamic>>()) {
        final username = row['username'] as String?;
        if (username != null && username.isNotEmpty) {
          names[row['id'] as String] = username;
        }
      }
    }
    return names;
  }

  /// Buyer confirms the package arrived, releasing the escrow.
  ///
  /// `confirm_receipt` refuses anything but a shipped settlement the courier
  /// has recorded as delivered, with no open dispute — [OrderModel]'s
  /// `canConfirmReceipt` mirrors those rules so the button only appears
  /// where the call would succeed.
  Future<String?> confirmReceipt(int orderItemId) async {
    if (_uid == null) return 'Sesi berakhir.';
    try {
      final result = await _client.rpc(
        'confirm_receipt',
        params: {'p_match_id': orderItemId},
      );
      if (result is! Map) return 'Gagal mengonfirmasi penerimaan.';
      if (result['ok'] == true || result['error'] == null) return null;

      return switch (result['error']) {
        'not_delivered_yet' => 'Paket belum tercatat sampai oleh kurir.',
        'dispute_open' => 'Ada komplain terbuka untuk pesanan ini.',
        'invalid_status' => 'Pesanan ini belum bisa dikonfirmasi.',
        'forbidden' => 'Kamu bukan pembeli pesanan ini.',
        _ => 'Gagal mengonfirmasi penerimaan.',
      };
    } on PostgrestException catch (e) {
      return userFacingError(e);
    }
  }

  /// The dispute an order's "Lihat komplain" opens, by any reference the
  /// order screens take. Disputes hang off the order's items, so this walks
  /// them: the newest unresolved one wins, then the newest of any kind.
  Future<String?> fetchDisputeSlug(String orderSlug) async {
    if (_uid == null) return null;

    final order = await _orderRowByRef(orderSlug, 'id, slug, order_items(id)');
    if (order == null) return null;

    final itemIds = embeddedRows(
      order['order_items'],
    ).map((item) => (item['id'] as num).toInt()).toList();
    if (itemIds.isEmpty) return null;

    final rows = await _client
        .from('disputes')
        .select('slug, current_status')
        .inFilter('order_item_id', itemIds)
        .order('opened_at', ascending: false);
    if (rows.isEmpty) return null;
    final open = rows.where(
      (r) => activeDisputeStatuses.contains(r['current_status']),
    );
    return (open.firstOrNull ?? rows.first)['slug'] as String?;
  }

  /// Ports `uploadEntryPhotos` — every photo of one entry goes under the
  /// settlement's folder in `dispute-evidence`, the only shape the bucket's
  /// insert policy and `_dispute_evidence_url_in_order` accept.
  ///
  /// Returns the public-form URLs the route's `TrustedEvidenceUrl` checks
  /// for; the bucket is private, so they are identifiers rather than links.
  Future<List<String>> uploadDisputeEvidence(
    String settlementSlug,
    List<DisputeEvidencePhoto> photos,
  ) async {
    final bucket = _client.storage.from('dispute-evidence');
    final random = Random();
    final urls = <String>[];
    for (final photo in photos) {
      final suffix = random.nextInt(1 << 30).toRadixString(36);
      final path =
          '$settlementSlug/photo-${DateTime.now().millisecondsSinceEpoch}'
          '-$suffix.${photo.extension}';
      await bucket.uploadBinary(
        path,
        photo.bytes,
        fileOptions: FileOptions(
          cacheControl: '3600',
          upsert: false,
          contentType: photo.contentType,
        ),
      );
      urls.add(bucket.getPublicUrl(path));
    }
    return urls;
  }

  /// `POST /api/orders/[slug]/disputes`. [anchorItemSlug] is an
  /// `order_items.slug` of this order: the route resolves the order from an
  /// item, not from `orders.slug`. The batch is all-or-nothing.
  Future<({String? error, int disputesOpened})> openDisputes(
    String anchorItemSlug,
    List<OpenDisputeEntry> entries,
  ) async {
    try {
      final response = await _api.post('/api/orders/$anchorItemSlug/disputes', {
        'entries': entries.map((entry) => entry.toJson()).toList(),
      });
      if (response['ok'] != true) {
        return (
          error: response['error'] as String? ?? 'Gagal mengirim komplain',
          disputesOpened: 0,
        );
      }
      return (
        error: null,
        disputesOpened: (response['disputesOpened'] as num?)?.toInt() ?? 0,
      );
    } on ApiException catch (e) {
      return (error: userFacingError(e), disputesOpened: 0);
    }
  }

  /// `POST /api/order-items/[slug]/release-siblings` — pays the seller out
  /// for the lines the buyer chose not to complain about. Best-effort, as on
  /// web: the disputes are already open by the time this runs.
  Future<void> releaseNonDisputedSiblings(String itemSlug) async {
    try {
      await _api.post('/api/order-items/$itemSlug/release-siblings', const {});
    } on ApiException {
      // Web logs and moves on too; failing here can't un-open the disputes.
    }
  }

  /// `POST /api/shipments/[shipmentSlug]/report-lost` — the not-received
  /// complaint, which covers the whole shipment rather than chosen items.
  ///
  /// Returns null on success, or a message to show.
  Future<String?> reportNotReceived(String shipmentSlug) async {
    try {
      final response = await _api.post(
        '/api/shipments/$shipmentSlug/report-lost',
        const {},
      );
      if (response['ok'] == true) return null;
      return response['error'] as String? ?? 'Gagal mengajukan komplain';
    } on ApiException catch (e) {
      return userFacingError(e);
    }
  }
}

/// The counterparty's display identity, assembled from the two sources a
/// buyer is allowed to read.
class _SellerIdentity {
  const _SellerIdentity({
    this.username,
    this.avatarUrl,
    this.logoUrl,
    this.slug,
    this.storeName,
  });

  final String? username;
  final String? avatarUrl;
  final String? logoUrl;
  final String? slug;
  final String? storeName;
}

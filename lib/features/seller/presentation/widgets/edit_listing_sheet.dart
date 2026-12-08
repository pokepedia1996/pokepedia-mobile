import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../repository/models/seller_listing.dart';

/// What the seller changed. A null field was left as it was, so only the
/// changed values are sent.
typedef ListingEdit = ({int? price, int? quantity});

/// Asks for a listing's new price and quantity.
///
/// An active listing ([SellerListing.isEditable]) gets both fields,
/// prefilled; the caller saves them with `update_order_self`. A sold-out or
/// expired one ([SellerListing.canRestock]) gets the quantity only, for
/// `restock_listing`, which puts it back on the market at its price.
///
/// Returns null when the seller closes the sheet or changes nothing.
Future<ListingEdit?> showEditListingSheet(
  BuildContext context,
  SellerListing listing,
) {
  return showModalBottomSheet<ListingEdit>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: Theme.of(context).cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
    ),
    builder: (_) => EditListingSheet(listing: listing),
  );
}

class EditListingSheet extends StatefulWidget {
  const EditListingSheet({super.key, required this.listing});

  final SellerListing listing;

  static const maxQuantity = 99;
  static const maxPrice = 999999999;

  @override
  State<EditListingSheet> createState() => _EditListingSheetState();
}

class _EditListingSheetState extends State<EditListingSheet> {
  late final bool _restock = !widget.listing.isEditable;

  late final _price = TextEditingController(text: '${widget.listing.price}');

  // Restocking starts from one: the old quantity was sold, and the new
  // stock is what the seller has in hand now.
  late final _quantity = TextEditingController(
    text: _restock ? '1' : '${widget.listing.quantity}',
  );

  String? _priceError;
  String? _quantityError;

  @override
  void dispose() {
    _price.dispose();
    _quantity.dispose();
    super.dispose();
  }

  void _submit() {
    final listing = widget.listing;
    final price = int.tryParse(_price.text.trim());
    final quantity = int.tryParse(_quantity.text.trim());

    final priceOk =
        price != null && price > 0 && price <= EditListingSheet.maxPrice;
    final quantityOk =
        quantity != null &&
        quantity >= 1 &&
        quantity <= EditListingSheet.maxQuantity;
    setState(() {
      _priceError = _restock || priceOk ? null : 'Masukkan harga yang valid.';
      _quantityError = quantityOk
          ? null
          : 'Jumlah 1 sampai ${EditListingSheet.maxQuantity}.';
    });
    if (_priceError != null || _quantityError != null) return;

    if (_restock) {
      Navigator.of(context).pop((price: null, quantity: quantity));
      return;
    }
    final edit = (
      price: price == listing.price ? null : price,
      quantity: quantity == listing.quantity ? null : quantity,
    );
    Navigator.of(
      context,
    ).pop(edit.price == null && edit.quantity == null ? null : edit);
  }

  @override
  Widget build(BuildContext context) {
    final listing = widget.listing;
    final muted = context.mutedForeground;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _restock ? 'Tambah stok' : 'Ubah harga & stok',
            style: AppTypography.h3(context.appColors.onSurface),
          ),
          const SizedBox(height: 4),
          Text(listing.card.name, style: AppTypography.bodySm(muted)),
          if (_restock) ...[
            const SizedBox(height: 4),
            Text(
              'Listing dipasang lagi di market dengan harga '
              '${formatRupiah(listing.price)}.',
              style: AppTypography.caption(muted),
            ),
          ],
          const SizedBox(height: 16),
          if (!_restock) ...[
            TextField(
              key: const ValueKey('edit-listing-price'),
              controller: _price,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'Harga jual',
                prefixText: 'Rp ',
                errorText: _priceError,
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            key: const ValueKey('edit-listing-quantity'),
            controller: _quantity,
            autofocus: _restock,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: _restock ? 'Jumlah dijual' : 'Jumlah stok',
              helperText: 'Maksimal ${EditListingSheet.maxQuantity}',
              errorText: _quantityError,
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _submit,
            child: Text(_restock ? 'Pasang lagi' : 'Simpan'),
          ),
        ],
      ),
    );
  }
}

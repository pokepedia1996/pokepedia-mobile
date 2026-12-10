import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../usecase/cart_notifier.dart';
import '../repository/cart_repository.dart';
import '../../user/presentation/phone_verification.dart';

Future<void> addToCartWithVerification(
  BuildContext context,
  WidgetRef ref,
  int listingId,
  int quantity,
) async {
  try {
    await ref.read(cartProvider.notifier).add(listingId, quantity);
  } on CartException catch (error) {
    if (error.code != 'phone_not_verified' || !context.mounted) rethrow;
    final verified = await showPhoneVerification(context, ref);
    if (!verified || !context.mounted) {
      throw const CartException('phone_verification_cancelled');
    }
    await ref.read(cartProvider.notifier).add(listingId, quantity);
  }
}

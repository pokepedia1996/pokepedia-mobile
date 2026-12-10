import '../../core/utils/image_url.dart';

/// Accepted deals can contain catalog art or photos of the offered copy.
String? checkoutSnapshotImage(Map<String, dynamic> snapshot) {
  for (final value in [
    snapshot['card_image'],
    snapshot['card_image_url'],
    if (snapshot['photos'] is List) ...snapshot['photos'] as List,
    if (snapshot['photo_urls'] is List) ...snapshot['photo_urls'] as List,
  ]) {
    if (value is String && value.trim().isNotEmpty) {
      return proxyImageUrl(value.trim());
    }
  }
  return null;
}

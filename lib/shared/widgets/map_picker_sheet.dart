import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import '../utils/device_location.dart';
import 'app_search_field.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_radius.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../utils/geocode.dart';

final mapGeocoderProvider = Provider(
  (ref) => (reverse: reverseGeocode, search: searchPlace),
);

typedef MapPicker =
    Future<PickedLocation?> Function(
      BuildContext context, {
      double? initialLatitude,
      double? initialLongitude,
      bool startAtCurrentLocation,
    });
final addressMapPickerProvider = Provider<MapPicker>((ref) => showMapPicker);

/// What the picker hands back: where the pin ended up, and whatever Nominatim
/// knows about that point.
class PickedLocation {
  const PickedLocation({
    required this.latitude,
    required this.longitude,
    this.result,
  });

  final double latitude;
  final double longitude;
  final GeocodeResult? result;
}

/// Ports `features/address/components/map-picker.tsx` — drop a pin, search a
/// place, and read back the address there.
///
/// Same tiles and same geocoder as web (OpenStreetMap + Nominatim), so no API
/// key is involved and nothing new has to be provisioned to ship it.
Future<PickedLocation?> showMapPicker(
  BuildContext context, {
  double? initialLatitude,
  double? initialLongitude,
  bool startAtCurrentLocation = false,
}) {
  return showModalBottomSheet<PickedLocation>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
    ),
    builder: (_) => _MapPickerSheet(
      initialLatitude: initialLatitude,
      initialLongitude: initialLongitude,
      startAtCurrentLocation: startAtCurrentLocation,
    ),
  );
}

/// Monas. Where the map opens when the seller has never set a point.
const _defaultCenter = LatLng(-6.1754, 106.8272);

class _MapPickerSheet extends ConsumerStatefulWidget {
  const _MapPickerSheet({
    this.initialLatitude,
    this.initialLongitude,
    this.startAtCurrentLocation = false,
  });
  final bool startAtCurrentLocation;

  final double? initialLatitude;
  final double? initialLongitude;

  @override
  ConsumerState<_MapPickerSheet> createState() => _MapPickerSheetState();
}

class _MapPickerSheetState extends ConsumerState<_MapPickerSheet> {
  final _controller = MapController();
  final _search = TextEditingController();

  late LatLng _center =
      widget.initialLatitude != null && widget.initialLongitude != null
      ? LatLng(widget.initialLatitude!, widget.initialLongitude!)
      : _defaultCenter;

  GeocodeResult? _address;
  bool _resolving = false;
  bool _searching = false;
  Timer? _settle;
  int _generation = 0;
  bool _locating = false;
  String? _locationError;
  late bool _selected =
      widget.initialLatitude != null && widget.initialLongitude != null;

  Future<void> _locate() async {
    if (_locating) return;
    FocusScope.of(context).unfocus();
    final generation = ++_generation;
    _settle?.cancel();
    setState(() {
      _locating = true;
      _locationError = null;
    });
    try {
      final point = await ref.read(currentLocationProvider)();
      if (!mounted || generation != _generation) return;
      _controller.move(point, 16);
      setState(() {
        _center = point;
        _selected = true;
      });
      await _resolve(point);
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() {
          _locationError = error is LocationUnavailable
              ? error.message
              : 'Lokasi belum bisa dimuat. Cari alamat atau geser peta.';
          _resolving = false;
        });
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  void initState() {
    super.initState();
    // Name the point the map opens on, so the sheet isn't blank before the
    // first drag.
    if (_selected) _resolve(_center);
    if (widget.startAtCurrentLocation) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _locate();
      });
    }
  }

  @override
  void dispose() {
    _settle?.cancel();
    _search.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// Reverse-geocodes after the map stops moving. Nominatim rate-limits, and
  /// a lookup per frame of a drag would both break the policy and be thrown
  /// away immediately.
  void _onMoved(MapCamera camera, bool hasGesture) {
    if (!hasGesture) return;
    ++_generation;
    setState(() {
      _selected = true;
      _address = null;
      _resolving = true;
    });
    _center = camera.center;
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 600), () {
      if (mounted) _resolve(_center);
    });
  }

  Future<void> _resolve(LatLng point) async {
    final generation = ++_generation;
    setState(() => _resolving = true);
    GeocodeResult result;
    try {
      result = await ref
          .read(mapGeocoderProvider)
          .reverse(point.latitude, point.longitude);
    } catch (_) {
      result = GeocodeResult.empty;
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _address = result;
      _resolving = false;
    });
  }

  Future<void> _runSearch() async {
    final query = _search.text.trim();
    if (query.isEmpty || _searching) return;

    final generation = ++_generation;
    _settle?.cancel();
    setState(() => _searching = true);
    final results = await ref.read(mapGeocoderProvider).search(query);
    if (!mounted) return;
    setState(() => _searching = false);

    if (generation != _generation) return;
    if (results.isEmpty) {
      setState(() => _resolving = false);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text('Lokasi tidak ditemukan.'),
            persist: false,
          ),
        );
      return;
    }

    FocusScope.of(context).unfocus();
    final first = results.first;
    final target = LatLng(first.latitude, first.longitude);
    _controller.move(target, 16);
    setState(() {
      _center = target;
      _selected = true;
      _resolving = false;
      _address = first;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final address = _address;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SizedBox(
          height:
              (MediaQuery.sizeOf(context).height -
                  MediaQuery.viewInsetsOf(context).bottom) *
              0.85,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Pilih Lokasi',
                        style: AppTypography.h3(colors.onSurface),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.x),
                      onPressed:
                          !_selected || _resolving || _locating || _searching
                          ? null
                          : () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: AppSearchField(
                  hintText: 'Cari alamat atau nama tempat',
                  controller: _search,
                  onSubmitted: (_) => _runSearch(),
                  trailing: _searching
                      ? const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : IconButton(
                          icon: const Icon(LucideIcons.arrowRight, size: 18),
                          visualDensity: VisualDensity.compact,
                          onPressed: _runSearch,
                        ),
                ),
              ),
              TextButton.icon(
                onPressed: _locating ? null : _locate,
                icon: const Icon(LucideIcons.locateFixed),
                label: Text(
                  _locating ? 'Mencari lokasimu...' : 'Pakai lokasiku',
                ),
              ),
              if (_locationError != null) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(_locationError!),
                ),
                TextButton(
                  onPressed: () => Geolocator.openAppSettings(),
                  child: const Text('Buka pengaturan lokasi'),
                ),
              ],
              Expanded(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    FlutterMap(
                      mapController: _controller,
                      options: MapOptions(
                        initialCenter: _center,
                        initialZoom: 16,
                        onPositionChanged: _onMoved,
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          // OSM's tile policy requires an identifying agent.
                          userAgentPackageName: 'id.pokepedia.mobile',
                        ),
                      ],
                    ),
                    // The pin is fixed to the centre of the viewport and the
                    // map moves under it, which is steadier on a phone than
                    // dragging a marker with a fingertip over it.
                    IgnorePointer(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 28),
                        child: Icon(
                          LucideIcons.mapPin,
                          size: 40,
                          color: colors.primary,
                          shadows: const [
                            Shadow(blurRadius: 6, color: Colors.black26),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: context.borderColor)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          LucideIcons.mapPin,
                          size: 16,
                          color: context.mutedForeground,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _resolving
                                ? 'Mencari alamat...'
                                : address?.displayName ??
                                      'Geser peta untuk menandai lokasi',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.caption(
                              context.mutedForeground,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ElevatedButton(
                      onPressed:
                          !_selected || _resolving || _locating || _searching
                          ? null
                          : () => Navigator.of(context).pop(
                              PickedLocation(
                                latitude: _center.latitude,
                                longitude: _center.longitude,
                                result: address,
                              ),
                            ),
                      child: const Text('Pakai lokasi ini'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Finds where the device is. A provider so tests can stand in for GPS.
final currentLocationProvider = Provider<Future<LatLng> Function()>(
  (ref) => _deviceLocation,
);

/// Thrown with what to tell the user when the location can't be had.
class LocationUnavailable implements Exception {
  const LocationUnavailable(this.message);
  final String message;
}

Future<LatLng> _deviceLocation() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw const LocationUnavailable('Nyalakan lokasi (GPS) di HP-mu dulu.');
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.denied ||
      permission == LocationPermission.deniedForever) {
    throw const LocationUnavailable(
      'Izin lokasi ditolak. Cari alamatmu atau geser peta.',
    );
  }
  final position = await Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      timeLimit: Duration(seconds: 15),
    ),
  );
  return LatLng(position.latitude, position.longitude);
}

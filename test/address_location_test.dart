import 'package:latlong2/latlong.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/features/account/presentation/widgets/address_form_sheet.dart';
import 'package:pokepedia_mobile/features/account/repository/address_repository.dart';
import 'package:pokepedia_mobile/features/account/usecase/address_notifier.dart';
import 'package:pokepedia_mobile/shared/widgets/map_picker_sheet.dart';
import 'package:pokepedia_mobile/shared/utils/device_location.dart';
import 'package:pokepedia_mobile/shared/utils/geocode.dart';

class _Addresses implements AddressRepository {
  Invocation? saved;
  @override
  dynamic noSuchMethod(Invocation invocation) {
    saved = invocation;
    return Future<String?>.value(null);
  }
}

void main() {
  testWidgets('pin fills regions only, and the typed street keeps the pin', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _Addresses();
    final catalog = await tester.runAsync(AreaCatalog.load);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          addressRepositoryProvider.overrideWithValue(repository),
          areaCatalogProvider.overrideWith((ref) async => catalog!),
          addressMapPickerProvider.overrideWithValue((
            context, {
            initialLatitude,
            initialLongitude,
            startAtCurrentLocation = false,
          }) async {
            expect(startAtCurrentLocation, true);
            return const PickedLocation(
              latitude: -7.25,
              longitude: 112.65,
              result: GeocodeResult(
                province: 'Jawa Timur',
                city: 'Kota Surabaya',
                district: 'Sambikerep',
                postalCode: '60218',
                street: 'Jl. Contoh 12',
              ),
            );
          }),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAddressFormSheet(context),
                child: const Text('Add'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Rumah');
    await tester.enterText(find.byType(TextField).at(1), 'Buyer');
    await tester.enterText(find.byType(TextField).at(2), '081234567890');
    await tester.ensureVisible(find.text('Pakai lokasiku'));
    await tester.tap(find.text('Pakai lokasiku'));
    await tester.pumpAndSettle();
    expect(find.text('Kota Surabaya'), findsOneWidget);
    expect(find.text('Sambikerep'), findsOneWidget);
    expect(find.text('Jl. Contoh 12'), findsNothing);
    expect(find.text('Buyer'), findsOneWidget);
    final street = find.widgetWithText(
      TextField,
      'Nama jalan, nomor rumah, RT/RW, patokan',
    );
    await tester.ensureVisible(street);
    await tester.enterText(street, 'Jl. Melati No. 8');
    await tester.ensureVisible(find.text('Pakai lokasiku'));
    await tester.tap(find.text('Pakai lokasiku'));
    await tester.pumpAndSettle();
    expect(find.text('Jl. Melati No. 8'), findsOneWidget);
    await tester.ensureVisible(find.text('Simpan Alamat'));
    await tester.tap(find.text('Simpan Alamat'));
    await tester.pumpAndSettle();
    expect(repository.saved?.memberName, #createAddress);
    expect(repository.saved?.namedArguments[#latitude], -7.25);
    expect(repository.saved?.namedArguments[#longitude], 112.65);
    expect(repository.saved?.namedArguments[#contactName], 'Buyer');
    expect(repository.saved?.namedArguments[#fullAddress], 'Jl. Melati No. 8');
  });

  testWidgets('default map center cannot be confirmed as an address', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentLocationProvider.overrideWithValue(
            () async => throw const LocationUnavailable('Izin lokasi ditolak.'),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showMapPicker(context, startAtCurrentLocation: true),
                child: const Text('Map'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Map'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Pakai lokasi ini'),
          )
          .onPressed,
      isNull,
    );
    expect(find.text('Izin lokasi ditolak.'), findsOneWidget);
    expect(find.text('Buka pengaturan lokasi'), findsOneWidget);
  });

  testWidgets(
    'GPS centers a confirmable pin and returns its geocoded address',
    (tester) async {
      PickedLocation? picked;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentLocationProvider.overrideWithValue(
              () async => const LatLng(-7.25, 112.65),
            ),
            mapGeocoderProvider.overrideWithValue((
              reverse: (double lat, double lng) async =>
                  const GeocodeResult(displayName: 'Surabaya'),
              search: (String query) async => <PlaceResult>[],
            )),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    picked = await showMapPicker(
                      context,
                      startAtCurrentLocation: true,
                    );
                  },
                  child: const Text('Map'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Map'));
      await tester.pumpAndSettle();
      expect(find.text('Surabaya'), findsOneWidget);
      await tester.tap(find.text('Pakai lokasi ini'));
      await tester.pumpAndSettle();
      expect(picked?.latitude, -7.25);
      expect(picked?.longitude, 112.65);
      expect(picked?.result?.displayName, 'Surabaya');
    },
  );
}

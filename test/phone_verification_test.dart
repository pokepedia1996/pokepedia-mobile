import 'package:pokepedia_mobile/features/cart/presentation/verified_cart_action.dart';
import 'package:pokepedia_mobile/features/cart/usecase/cart_notifier.dart';
import 'package:pokepedia_mobile/features/cart/repository/cart_repository.dart';
import 'package:pokepedia_mobile/features/cart/repository/models/cart_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pokepedia_mobile/core/providers/auth_provider.dart';
import 'package:pokepedia_mobile/core/network/pokepedia_api.dart';
import 'package:pokepedia_mobile/features/user/repository/phone_otp_repository.dart';
import 'package:pokepedia_mobile/features/user/presentation/phone_verification.dart';
import 'package:pokepedia_mobile/features/user/usecase/user_notifier.dart';

class _Auth extends AuthNotifier {
  @override
  Future<AppUser?> build() async =>
      const AppUser(id: 'buyer', email: 'buyer@example.com');
}

class _Otp extends PhoneOtpRepository {
  _Otp()
    : super(
        PokepediaApi(
          SupabaseClient(
            'http://localhost',
            'anon',
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          ),
        ),
      );
  String? verifiedPhone;
  bool fail = false;
  @override
  Future<String> send(String phone) async => '+628123456789';
  @override
  Future<void> verify({required String phone, required String code}) async {
    if (fail) throw const ApiException('Kode OTP tidak valid');
    verifiedPhone = phone;
  }
}

class _Cart extends CartNotifier {
  final calls = <(int, int)>[];
  @override
  List<CartItem> build() => [];
  @override
  Future<void> add(int id, int quantity) async {
    calls.add((id, quantity));
    if (calls.length == 1) throw const CartException('phone_not_verified');
  }
}

void main() {
  Future<void> open(
    WidgetTester tester,
    _Otp otp,
    ValueChanged<bool> result,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_Auth.new),
          phoneOtpRepositoryProvider.overrideWithValue(otp),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () async =>
                    result(await showPhoneVerification(context, ref)),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await ProviderScope.containerOf(
      tester.element(find.text('Open')),
    ).read(authProvider.future);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'OTP success returns verified and uses server-normalized number',
    (tester) async {
      final otp = _Otp();
      bool? result;
      await open(tester, otp, (v) => result = v);
      await tester.enterText(find.byType(TextField), '08123456789');
      await tester.pump();
      await tester.tap(find.text('Kirim Kode OTP'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '123456');
      await tester.pump();
      await tester.tap(find.text('Verifikasi'));
      await tester.pumpAndSettle();
      expect(result, true);
      expect(otp.verifiedPhone, '+628123456789');
    },
  );
  testWidgets('wrong OTP stays open and cancel never verifies', (tester) async {
    final otp = _Otp()..fail = true;
    bool? result;
    await open(tester, otp, (v) => result = v);
    await tester.enterText(find.byType(TextField), '08123456789');
    await tester.pump();
    await tester.tap(find.text('Kirim Kode OTP'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '000000');
    await tester.pump();
    await tester.tap(find.text('Verifikasi'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('Kirim ulang kode'), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(result, false);
    expect(otp.verifiedPhone, isNull);
  });

  testWidgets(
    'add to cart retries exactly once with the original listing and quantity',
    (tester) async {
      final otp = _Otp();
      final cart = _Cart();
      var completed = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_Auth.new),
            phoneOtpRepositoryProvider.overrideWithValue(otp),
            cartProvider.overrideWith(() => cart),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () async {
                    await addToCartWithVerification(context, ref, 42, 3);
                    completed = true;
                  },
                  child: const Text('Add'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await ProviderScope.containerOf(
        tester.element(find.text('Add')),
      ).read(authProvider.future);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(cart.calls, [(42, 3)]);
      await tester.enterText(find.byType(TextField), '08123456789');
      await tester.pump();
      await tester.tap(find.text('Kirim Kode OTP'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '123456');
      await tester.pump();
      await tester.tap(find.text('Verifikasi'));
      await tester.pumpAndSettle();
      expect(cart.calls, [(42, 3), (42, 3)]);
      expect(completed, true);
    },
  );

  testWidgets(
    'switching accounts cancels the gate instead of resuming the transaction',
    (tester) async {
      bool? result;
      await open(tester, _Otp(), (value) => result = value);
      final container = ProviderScope.containerOf(
        tester.element(find.text('Open')),
      );
      container.read(authProvider.notifier).state = const AsyncData(
        AppUser(id: 'other', email: 'other@example.com'),
      );
      await tester.pumpAndSettle();
      expect(result, false);
      expect(find.text('Verifikasi nomor HP'), findsNothing);
    },
  );
}

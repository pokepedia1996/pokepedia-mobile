import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/core/notifications/remote_push.dart';
import 'package:pokepedia_mobile/core/providers/auth_provider.dart';
import 'package:pokepedia_mobile/core/providers/supabase_provider.dart';
import 'package:pokepedia_mobile/features/notifications/repository/notifications_repository.dart';
import 'package:pokepedia_mobile/features/notifications/usecase/notification_push_notifier.dart';
import 'package:pokepedia_mobile/features/notifications/usecase/notifications_notifier.dart';
import 'package:pokepedia_mobile/features/notifications/usecase/remote_push_notifier.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _alice = AppUser(id: 'user-a', email: 'a@test.invalid');
const _bob = AppUser(id: 'user-b', email: 'b@test.invalid');

class _Auth extends AuthNotifier {
  _Auth(this._initial);
  final AppUser? _initial;

  @override
  Future<AppUser?> build() async => _initial;

  void switchTo(AppUser? user) => state = AsyncData(user);
}

class _Phone implements RemotePush {
  bool available = true;
  String? currentToken = 'tok-1';
  Object? tokenError;
  Completer<String?>? tokenGate;
  String? launchUrl;
  final refreshes = StreamController<String>.broadcast();
  final opened = StreamController<String>.broadcast();
  int deleted = 0;

  @override
  Future<bool> start() async => available;

  @override
  Future<String?> token() async {
    if (tokenGate != null) return tokenGate!.future;
    if (tokenError != null) throw tokenError!;
    return currentToken;
  }

  @override
  Stream<String> get tokenRefreshes => refreshes.stream;

  @override
  Future<void> deleteToken() async => deleted++;

  @override
  Future<String?> takeLaunchActionUrl() async {
    final url = launchUrl;
    launchUrl = null;
    return url;
  }

  @override
  Stream<String> get openedActionUrls => opened.stream;

  @override
  String get platform => 'android';

  @override
  Future<String?> appVersion() async => '1.2.5+17';
}

class _Repo implements NotificationsRepository {
  final registered = <String>[];
  final unregistered = <String>[];
  bool failRegister = false;
  String? lastPlatform;
  String? lastVersion;

  @override
  Future<void> registerPushToken({
    required String token,
    required String platform,
    String? appVersion,
  }) async {
    if (failRegister) throw Exception('offline');
    registered.add(token);
    lastPlatform = platform;
    lastVersion = appVersion;
  }

  @override
  Future<void> unregisterPushToken(String token) async =>
      unregistered.add(token);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Harness {
  _Harness({AppUser? user = _alice, this.permitted = true}) {
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => auth = _Auth(user)),
        remotePushProvider.overrideWithValue(phone),
        notificationsRepositoryProvider.overrideWithValue(repo),
        pushPermissionProvider.overrideWithValue(() async => permitted),
        notificationRouteOpenerProvider.overrideWithValue(opened.add),
        // Sign-out goes through a real client: no session, so no network.
        supabaseClientProvider.overrideWithValue(
          SupabaseClient(
            'http://127.0.0.1:9',
            'anon',
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          ),
        ),
      ],
    );
    container.listen(remotePushRegistrationProvider, (_, __) {});
  }

  late final ProviderContainer container;
  late _Auth auth;
  final phone = _Phone();
  final repo = _Repo();
  final opened = <String>[];
  bool permitted;

  bool get registered => container.read(remotePushRegistrationProvider);

  Future<void> settle() async {
    await container.read(authProvider.future);
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }
}

void main() {
  test('signed in, the phone is registered for the user', () async {
    final h = _Harness();
    await h.settle();

    expect(h.repo.registered, ['tok-1']);
    expect(h.repo.lastPlatform, 'android');
    expect(h.repo.lastVersion, '1.2.5+17');
    expect(h.registered, isTrue);
  });

  test('signed out, nothing is registered', () async {
    final h = _Harness(user: null);
    await h.settle();
    expect(h.repo.registered, isEmpty);
    expect(h.registered, isFalse);
  });

  test('permission declined: no token is registered', () async {
    final h = _Harness(permitted: false);
    await h.settle();
    expect(h.repo.registered, isEmpty);
    expect(h.registered, isFalse);
  });

  test('no Firebase on this platform: nothing, and no crash', () async {
    final h = _Harness();
    h.phone.available = false;
    await h.settle();
    expect(h.repo.registered, isEmpty);
    expect(h.registered, isFalse);
  });

  test('a token FCM rotates is registered too', () async {
    final h = _Harness();
    await h.settle();
    h.phone.refreshes.add('tok-2');
    await h.settle();
    expect(h.repo.registered, ['tok-1', 'tok-2']);
  });

  test('no token yet (iOS before APNs): the refresh registers it', () async {
    final h = _Harness();
    h.phone.tokenError = Exception('apns-token-not-set');
    await h.settle();
    expect(h.registered, isFalse);

    h.phone.refreshes.add('tok-late');
    await h.settle();
    expect(h.repo.registered, ['tok-late']);
    expect(h.registered, isTrue);
  });

  test('a failed registration leaves Realtime in charge', () async {
    final h = _Harness();
    h.repo.failRegister = true;
    await h.settle();
    expect(h.registered, isFalse);
  });

  test('a push that launched the app opens its screen, once', () async {
    final h = _Harness();
    h.phone.launchUrl = '/orders/abc-123';
    await h.settle();
    expect(h.opened, ['/orders/abc-123']);
  });

  test('a launch tap opens its screen even with permission declined', () async {
    final h = _Harness(permitted: false);
    h.phone.launchUrl = '/chat/room-9';
    await h.settle();
    expect(h.opened, ['/chat/room-9']);
  });

  test('a push tapped in the background opens its screen', () async {
    final h = _Harness();
    await h.settle();
    h.phone.opened.add('/orders/abc-123');
    await h.settle();
    expect(h.opened, ['/orders/abc-123']);
  });

  test('forgetDevice takes the phone off the account and off FCM', () async {
    final h = _Harness();
    await h.settle();

    await h.container
        .read(remotePushRegistrationProvider.notifier)
        .forgetDevice();

    expect(h.repo.unregistered, ['tok-1']);
    expect(h.phone.deleted, 1);
    expect(h.registered, isFalse);

    // No longer listening: a later tap or rotation does nothing.
    h.phone.refreshes.add('tok-2');
    await h.settle();
    expect(h.repo.registered, ['tok-1']);
  });

  test('forgetDevice with nothing registered calls nothing', () async {
    final h = _Harness(permitted: false);
    await h.settle();
    await h.container
        .read(remotePushRegistrationProvider.notifier)
        .forgetDevice();
    expect(h.repo.unregistered, isEmpty);
    expect(h.phone.deleted, 0);
  });

  test('signing out goes through forgetDevice first', () async {
    final h = _Harness();
    await h.settle();

    await h.container.read(authProvider.notifier).signOut();

    expect(h.repo.unregistered, ['tok-1']);
    expect(h.phone.deleted, 1);
  });

  test('a token that arrives after the user changed is not registered '
      'for the old one', () async {
    final h = _Harness();
    final gate = h.phone.tokenGate = Completer<String?>();
    await h.settle();

    // Alice's token is still coming when Bob signs in on the phone.
    h.phone.tokenGate = null;
    h.phone.currentToken = 'tok-bob';
    h.auth.switchTo(_bob);
    await h.settle();
    gate.complete('tok-alice');
    await h.settle();

    expect(h.repo.registered, ['tok-bob']);
  });
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notifications/local_push.dart';
import '../../../core/notifications/remote_push.dart';
import '../../../core/providers/auth_provider.dart';
import 'notification_push_notifier.dart';
import 'notification_route.dart';
import 'notifications_notifier.dart';

/// Push from the server while someone is signed in: registers this phone's
/// FCM token for them, opens the screen a tapped push names, and takes the
/// phone off their account on sign-out ([forgetDevice]).
///
/// The state is whether the server can reach this phone for the signed-in
/// user, a token registered. While it can, a row arriving over Realtime with
/// the app in the background is left to the push, which the OS is showing
/// already (see [deliveryFor]).
///
/// Watch it once, high in the tree, like [notificationPushProvider].
class RemotePushNotifier extends Notifier<bool> {
  StreamSubscription<String>? _refreshes;
  StreamSubscription<String>? _opened;

  /// The token registered for the signed-in user, to take off on sign-out.
  String? _token;

  /// Bumped on every sign-in and sign-out, so work started for one session
  /// never lands in the next.
  int _session = 0;

  @override
  bool build() {
    final userId = ref.watch(authProvider.select((a) => a.valueOrNull?.id));
    ref.onDispose(_teardown);
    final session = ++_session;
    if (userId != null) unawaited(_start(session));
    return false;
  }

  RemotePush get _push => ref.read(remotePushProvider);

  Future<void> _start(int session) async {
    if (!await _push.start() || session != _session) return;

    // Taps first: they need no permission. Only now, with the session known,
    // like LocalPush's launch route: a screen opened before auth resolves
    // can't see the user's rows.
    _opened = _push.openedActionUrls.listen(_open);
    final launched = await _push.takeLaunchActionUrl();
    if (session != _session) return;
    if (launched != null) _open(launched);

    // The same request the launch sheet made, so asking here never races
    // it. Declined: nothing would show, so nothing is registered.
    if (!await ref.read(pushPermissionProvider)() || session != _session) {
      return;
    }

    _refreshes = _push.tokenRefreshes.listen(
      (token) => unawaited(_register(session, token)),
    );
    final String? token;
    try {
      token = await _push.token();
    } catch (e) {
      // [tokenRefreshes] still delivers one when FCM has it.
      if (kDebugMode) debugPrint('[push] token unavailable: $e');
      return;
    }
    if (token != null) await _register(session, token);
  }

  Future<void> _register(int session, String token) async {
    if (session != _session) return;
    try {
      await ref
          .read(notificationsRepositoryProvider)
          .registerPushToken(
            token: token,
            platform: _push.platform,
            appVersion: await _push.appVersion(),
          );
    } catch (e) {
      // Realtime still delivers while the app runs; the next launch retries.
      if (kDebugMode) debugPrint('[push] register failed: $e');
      return;
    }
    if (session != _session) return;
    _token = token;
    state = true;
  }

  /// Takes this phone off the signed-in account: the server row, and the
  /// token itself at FCM, so a push that was already on its way fails and
  /// the server drops it. Called before signing out, while the session can
  /// still make the call. Never throws or holds sign-out up for long:
  /// signing out offline must still work, and the next account to sign in on
  /// the phone takes the token over anyway.
  Future<void> forgetDevice() async {
    final token = _token;
    _session++;
    _token = null;
    _teardown();
    state = false;
    if (token == null) return;

    await Future.wait([
      _quietly(
        ref.read(notificationsRepositoryProvider).unregisterPushToken(token),
      ),
      _quietly(_push.deleteToken()),
    ]).timeout(const Duration(seconds: 5), onTimeout: () => const []);
  }

  void _open(String actionUrl) {
    final route = appRouteForActionUrl(actionUrl);
    if (route != null) ref.read(notificationRouteOpenerProvider)(route);
  }

  void _teardown() {
    _refreshes?.cancel();
    _refreshes = null;
    _opened?.cancel();
    _opened = null;
  }
}

Future<void> _quietly(Future<void> call) async {
  try {
    await call;
  } catch (e) {
    if (kDebugMode) debugPrint('[push] $e');
  }
}

/// The phone's push service. A provider so tests can stand in for it.
final remotePushProvider = Provider<RemotePush>((ref) => FirebaseRemotePush());

/// Asks for (or reads back) notification permission. The same request the
/// app makes at launch ([LocalPush.requestPermission]).
final pushPermissionProvider = Provider<Future<bool> Function()>(
  (ref) => LocalPush.instance.requestPermission,
);

final remotePushRegistrationProvider =
    NotifierProvider<RemotePushNotifier, bool>(RemotePushNotifier.new);

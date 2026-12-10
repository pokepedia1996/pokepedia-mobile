import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'firebase_config.dart';

/// The phone's side of push from the server: Firebase Cloud Messaging.
///
/// The server's `push-notifications` function sends each new `notifications`
/// row to every phone token in `device_push_tokens`, through FCM (APNs on
/// iOS). The OS shows it even with the app closed; this gives the app the
/// token to register and the taps to route.
///
/// Behind an interface so tests can stand in for the phone.
///
/// On firebase_messaging 16, the Firebase iOS SDK 12 line: 17 moves to SDK
/// 13, which can't be installed next to Google Sign-In for iOS (GoogleSignIn
/// 9 needs App Check 11 and gtm-session-fetcher 3; SDK 13 needs 12 and 4+).
/// 17 also replaces tokens with installation IDs, which the server's FCM
/// call (`message.token`) doesn't target: move both together.
abstract class RemotePush {
  /// Starts Firebase. False where push can't work (no Firebase app for this
  /// platform, or it failed to start): the app then runs on Realtime alone.
  Future<bool> start();

  /// This phone's FCM token, or null when there isn't one yet (iOS before
  /// APNs has answered).
  Future<String?> token();

  /// A new token for this phone. FCM rotates them; each one is registered.
  Stream<String> get tokenRefreshes;

  /// Drops this phone's token at FCM, so anything still sent to it fails
  /// and the server deletes it.
  Future<void> deleteToken();

  /// The `action_url` of the notification whose tap launched the app, once.
  Future<String?> takeLaunchActionUrl();

  /// The `action_url` of a notification tapped while the app was running in
  /// the background.
  Stream<String> get openedActionUrls;

  /// "ios" or "android", as `register_push_token` takes it.
  String get platform;

  /// "1.2.5+17", stored with the token to tell old builds apart.
  Future<String?> appVersion();
}

/// [RemotePush] on Firebase.
class FirebaseRemotePush implements RemotePush {
  FirebaseRemotePush();

  Future<bool>? _started;

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;

  @override
  Future<bool> start() => _started ??= _start();

  Future<bool> _start() async {
    final options = FirebaseConfig.currentPlatform;
    if (options == null) return false;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: options);
      }
      // With the app in front, the in-app banner says it (Realtime); an OS
      // notification over the app would say it twice.
      await _messaging.setForegroundNotificationPresentationOptions();
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('[push] firebase start failed: $e');
      return false;
    }
  }

  @override
  Future<String?> token() async {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      // FCM's token is minted from the APNs one, which iOS hands over a
      // moment after launch; asking before that throws. If it never comes
      // (no network yet), [tokenRefreshes] delivers it later.
      for (var attempt = 0; attempt < 5; attempt++) {
        if (await _messaging.getAPNSToken() != null) break;
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      if (await _messaging.getAPNSToken() == null) return null;
    }
    return _messaging.getToken();
  }

  @override
  Stream<String> get tokenRefreshes => _messaging.onTokenRefresh;

  @override
  Future<void> deleteToken() => _messaging.deleteToken();

  @override
  Future<String?> takeLaunchActionUrl() async {
    final message = await _messaging.getInitialMessage();
    return _actionUrl(message);
  }

  @override
  Stream<String> get openedActionUrls => FirebaseMessaging.onMessageOpenedApp
      .map(_actionUrl)
      .where((url) => url != null)
      .cast<String>();

  @override
  String get platform =>
      defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  @override
  Future<String?> appVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return '${info.version}+${info.buildNumber}';
    } catch (_) {
      return null;
    }
  }

  static String? _actionUrl(RemoteMessage? message) {
    final url = message?.data['actionUrl'];
    return url is String && url.isNotEmpty ? url : null;
  }
}

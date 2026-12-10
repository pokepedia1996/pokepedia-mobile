import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'remote_push.dart';

/// Raises OS notifications from inside the app.
///
/// For a `notifications` row that reached the running app over Realtime.
/// Push from the server, which reaches a closed app too, is [RemotePush]
/// (FCM); when that is registered, a backgrounded app leaves the
/// notification to it rather than raising a second one (see `deliveryFor`).
/// This stays the path for phones FCM can't reach: permission given but no
/// token yet, or no Google Play services.
class LocalPush {
  LocalPush._();

  static final instance = LocalPush._();

  final _plugin = FlutterLocalNotificationsPlugin();

  /// Emits the app route of a notification the user tapped — already
  /// resolved from its `action_url` when it was shown.
  final _taps = StreamController<String>.broadcast();
  Stream<String> get taps => _taps.stream;

  /// A tap that launched the app, held until someone asks for it.
  ///
  /// This cannot go out on [taps]: the payload is discovered inside [init],
  /// and every listener attaches *after* awaiting that same call, so a
  /// broadcast stream has nobody on it yet and drops the event on the floor.
  /// Tapping a notification that starts the app from cold then did nothing at
  /// all. Held here instead, and claimed once by [takeLaunchRoute].
  String? _launchRoute;

  bool _ready = false;
  bool _permitted = false;

  /// The permission request in flight. Launch and push registration both
  /// ask; two requests at once would race the OS sheet.
  Future<bool>? _asking;

  /// The channel the rows land in. Android groups and lets the user silence
  /// notifications per channel, so this is deliberately one channel for
  /// "things that happened on your account" rather than one per type.
  static const _channel = AndroidNotificationChannel(
    'account_activity',
    'Aktivitas akun',
    description: 'Pesanan, komplain, penawaran, dan pesan dari pembeli.',
    importance: Importance.high,
  );

  Future<void> init() async {
    if (_ready) return;
    _ready = true;

    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          // Not here: [requestPermission] asks once the first frame is up, so
          // the sheet sits over the app rather than a blank launch screen.
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) _taps.add(payload);
      },
    );

    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_channel);

    // A tap that started the app from cold: the payload is waiting here
    // rather than on the callback above.
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final payload = launch?.notificationResponse?.payload;
    if (launch?.didNotificationLaunchApp == true &&
        payload != null &&
        payload.isNotEmpty) {
      _launchRoute = payload;
    }
  }

  /// The route a cold-start tap asked for, or null. Returns it once: a second
  /// caller — or a later sign-in rebuilding the listener — must not send the
  /// user back to the same screen again.
  String? takeLaunchRoute() {
    final route = _launchRoute;
    _launchRoute = null;
    return route;
  }

  /// Asks for notification permission up front, at launch. The OS shows its
  /// sheet once; after that this only reads the answer back.
  Future<bool> requestPermission() =>
      _asking ??= _requestPermission().whenComplete(() => _asking = null);

  Future<bool> _requestPermission() async {
    try {
      await init();
      return await _ensurePermission();
    } catch (e) {
      // No platform to ask (tests, an unsupported host): the app runs on
      // without notifications rather than failing at launch.
      if (kDebugMode) debugPrint('[push] permission request failed: $e');
      return false;
    }
  }

  /// Asks for permission if it hasn't been settled yet. Returns false when
  /// the user has said no — nothing is posted in that case.
  Future<bool> _ensurePermission() async {
    if (_permitted) return true;
    if (Platform.isAndroid) {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      _permitted = await android?.requestNotificationsPermission() ?? false;
    } else if (Platform.isIOS) {
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      _permitted =
          await ios?.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          ) ??
          false;
    } else {
      _permitted = true;
    }
    return _permitted;
  }

  /// Shows one notification. [payload] travels back on [taps] when it is
  /// tapped — the app route to open, already resolved.
  Future<void> show({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    await init();
    if (!await _ensurePermission()) return;

    try {
      await _plugin.show(
        id,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            _channel.id,
            _channel.name,
            channelDescription: _channel.description,
            importance: Importance.high,
            priority: Priority.high,
            // The body is usually one line, but "pesanan #x dibatalkan
            // karena ..." is not; let it expand rather than ellipsing.
            styleInformation: BigTextStyleInformation(body),
          ),
          iOS: const DarwinNotificationDetails(),
        ),
        payload: payload,
      );
    } catch (e) {
      // A notification that cannot be shown is not worth crashing over.
      if (kDebugMode) debugPrint('[push] show failed: $e');
    }
  }
}

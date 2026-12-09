// Firebase settings for the app, from the configs downloaded from the
// Firebase console (project pokepedia-1ae99): what `flutterfire configure`
// generates, kept here instead of GoogleService-Info.plist in the Xcode
// project and the google-services Gradle plugin.
//
// Used for push only (firebase_messaging). These identify the app to
// Firebase and ship inside every build; they are not secrets. The secret
// half, the service account that sends, lives on the server.
//
// To change them, download the configs again and update the values.

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

class FirebaseConfig {
  const FirebaseConfig._();

  /// The current platform's options, or null where the app has no Firebase
  /// app (web, desktop, tests).
  static FirebaseOptions? get currentPlatform {
    if (kIsWeb) return null;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => android,
      TargetPlatform.iOS => ios,
      _ => null,
    };
  }

  static const android = FirebaseOptions(
    apiKey: 'AIzaSyD8B2KkGQeS7yCgfATOqoEsrg0FdZ68bf8',
    appId: '1:646569669552:android:bf555d50787ea4ce1a9c75',
    messagingSenderId: '646569669552',
    projectId: 'pokepedia-1ae99',
    storageBucket: 'pokepedia-1ae99.firebasestorage.app',
  );

  static const ios = FirebaseOptions(
    apiKey: 'AIzaSyCNSmf-c80i2XSpXCt4Y-9lUuZDkQxPqOE',
    appId: '1:646569669552:ios:c4906965a989b54e1a9c75',
    messagingSenderId: '646569669552',
    projectId: 'pokepedia-1ae99',
    storageBucket: 'pokepedia-1ae99.firebasestorage.app',
    iosBundleId: 'id.pokepedia.app',
  );
}

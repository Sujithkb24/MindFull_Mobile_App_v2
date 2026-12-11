import 'dart:ui';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config/env.dart';
import '../core/network/failures.dart';
import '../core/notifications/notification_service.dart';
import '../core/providers.dart';
import '../core/storage/database.dart';
import '../features/activity/background_sync.dart';
import 'app.dart';

void logError(Object e, StackTrace? s) {
  if (!kDebugMode) return;
  debugPrint('error: ${e.runtimeType}');
  if (s != null) debugPrintStack(stackTrace: s);
}

Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  if (Env.useEmulators) {
    await FirebaseAuth.instance.useAuthEmulator(Env.emulatorHost, 9099);
    FirebaseFirestore.instance.useFirestoreEmulator(Env.emulatorHost, 8080);
  }
  try {
    // Play Integrity only works for Play-distributed builds; this is an APK for
    // project use, so the debug provider is used (register the debug token).
    await FirebaseAppCheck.instance.activate(
      androidProvider: AndroidProvider.debug,
    );
  } catch (_) {}
  FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);
  FlutterError.onError = (d) => logError(d.exception, d.stack);
  PlatformDispatcher.instance.onError = (e, s) {
    logError(e, s);
    return true;
  };

  final prefs =
      await SharedPreferences.getInstance(); // read before runApp: no theme flash
  final db = await AppDatabase.open();
  final info = await PackageInfo.fromPlatform();
  await initBackgroundSync();

  runApp(
    ProviderScope(
      // Retry only network failures, never validation or permission errors.
      retry: (count, error) => error is NetworkFailure && count < 2
          ? Duration(seconds: 2 << count)
          : null,
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        databaseProvider.overrideWithValue(db),
        appVersionProvider.overrideWithValue(
          '${info.version}+${info.buildNumber}',
        ),
      ],
      child: const MindFullApp(),
    ),
  );
}

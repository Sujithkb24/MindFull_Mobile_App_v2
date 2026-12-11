import 'dart:ui' as ui;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth/auth_service.dart';
import 'l10n/strings.dart';
import 'network/api_client.dart';
import 'storage/database.dart';
import 'storage/outbox_service.dart';

// Overridden in bootstrap().
final prefsProvider = Provider<SharedPreferences>(
  (_) => throw UnimplementedError(),
);
final databaseProvider = Provider<AppDatabase>(
  (_) => throw UnimplementedError(),
);
final appVersionProvider = Provider<String>((_) => '1.0.0+1');

// ---- Settings stored on the device ----
class LocaleController extends Notifier<Locale> {
  @override
  Locale build() {
    final saved = ref.read(prefsProvider).getString('locale');
    if (saved != null) return Locale(saved);
    final dev = ui.PlatformDispatcher.instance.locale.languageCode;
    return AppStrings.supported.any((l) => l.languageCode == dev)
        ? Locale(dev)
        : const Locale('en');
  }

  Future<void> set(Locale l) async {
    state = l;
    await ref.read(prefsProvider).setString('locale', l.languageCode);
  }
}

final localeProvider = NotifierProvider<LocaleController, Locale>(
  LocaleController.new,
);

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.values.byName(
    ref.read(prefsProvider).getString('themeMode') ?? 'light',
  ); // light by default

  Future<void> set(ThemeMode m) async {
    state = m;
    await ref.read(prefsProvider).setString('themeMode', m.name);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);

class PrefBool extends Notifier<bool> {
  PrefBool(this.key, this.fallback);
  final String key;
  final bool fallback;
  @override
  bool build() => ref.read(prefsProvider).getBool(key) ?? fallback;
  Future<void> set(bool v) async {
    state = v;
    await ref.read(prefsProvider).setBool(key, v);
  }
}

final reduceMotionProvider = NotifierProvider<PrefBool, bool>(
  () => PrefBool('reduceMotion', false),
);
final hideInRecentsProvider = NotifierProvider<PrefBool, bool>(
  () => PrefBool('hideInRecents', false),
);

/// Session-only flag: has the student completed/skipped the face check-in this app session?
class FaceCheckinDone extends Notifier<bool> {
  @override
  bool build() => false;
  void markDone() => state = true;
  void reset() => state = false;
}

final faceCheckinDoneProvider = NotifierProvider<FaceCheckinDone, bool>(
  FaceCheckinDone.new,
);

// ---- Services ----
final authServiceProvider = Provider<AuthService>((_) => AuthService());

final apiClientProvider = Provider<ApiClient>(
  (ref) => ApiClient(
    language: () => ref.read(localeProvider).languageCode,
    appVersion: ref.read(appVersionProvider),
  ),
);

final outboxProvider = Provider<OutboxService>(
  (ref) =>
      OutboxService(ref.read(databaseProvider), ref.read(apiClientProvider)),
);

final connectivityProvider = StreamProvider<bool>((ref) async* {
  final c = Connectivity();
  bool online(List<ConnectivityResult> r) =>
      r.any((e) => e != ConnectivityResult.none);
  yield online(await c.checkConnectivity());
  yield* c.onConnectivityChanged.map(online);
});

/// Whether the media-query reduce-motion flag or the app setting asks for calm motion.
bool reduceMotionOf(BuildContext c, WidgetRef ref) =>
    ref.watch(reduceMotionProvider) || MediaQuery.of(c).disableAnimations;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/auth/session_controller.dart';
import '../core/auth/session_state.dart';
import '../core/l10n/strings.dart';
import '../core/notifications/notification_service.dart';
import '../core/providers.dart';
import '../core/ui/theme.dart';
import '../features/activity/health_sync_service.dart';
import 'router.dart';

class MindFullApp extends ConsumerStatefulWidget {
  const MindFullApp({super.key});
  @override
  ConsumerState<MindFullApp> createState() => _MindFullAppState();
}

class _MindFullAppState extends ConsumerState<MindFullApp> with WidgetsBindingObserver {
  static const _secure = MethodChannel('mindfull/secure');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.read(notificationServiceProvider).init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      // Sync on app resume; also refreshes session (guardian waiting screen).
      ref.read(outboxProvider).scheduleFlush();
      final st = ref.read(sessionProvider).asData?.value;
      if (st is StudentPendingGuardian) ref.read(sessionProvider.notifier).refresh();
      if (st is StudentActive) ref.read(healthSyncProvider).syncIfDue();
    }
    if (s == AppLifecycleState.paused || s == AppLifecycleState.inactive) {
      if (ref.read(sessionProvider).asData?.value is StudentActive) {
        ref.read(healthSyncProvider).syncIfDue(force: true, onlyToday: true);
      }
    }
  }

  /// Secure window flag (no screenshots, hidden in recents) when the setting is on.
  Future<void> _applySecure(bool on) async {
    try {
      await _secure.invokeMethod('setSecure', on);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    final router = ref.watch(routerProvider);
    final hide = ref.watch(hideInRecentsProvider);
    _applySecure(hide);

    // Flush the outbox when connectivity returns.
    ref.listen(connectivityProvider, (prev, next) {
      if (next.asData?.value == true) ref.read(outboxProvider).scheduleFlush();
    });
    // Keep notification routing role-aware and register the FCM token after sign-in.
    ref.listen(sessionProvider, (prev, next) {
      final st = next.asData?.value;
      final ns = ref.read(notificationServiceProvider);
      ns.isParent = st is ParentActive;
      if (st is StudentActive || st is ParentActive) {
        ns.registerToken();
        final pending = ns.takePending();
        if (pending != null) router.go(pending);
      }
    });

    return MaterialApp.router(
      title: 'MindFull',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      locale: locale,
      supportedLocales: AppStrings.supported,
      localizationsDelegates: const [
        AppStrings.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      themeMode: ref.watch(themeModeProvider),
      theme: buildTheme(Brightness.light, locale),
      darkTheme: buildTheme(Brightness.dark, locale),
    );
  }
}

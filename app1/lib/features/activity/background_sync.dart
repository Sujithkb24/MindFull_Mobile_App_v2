import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/providers.dart';
import '../../core/storage/database.dart';
import 'health_sync_service.dart';

const _taskName = 'mindfull.periodicSync';

/// WorkManager entry point. Runs about every 6 hours (Android decides the exact
/// time). Flushes the outbox and syncs health data when the permission allows it.
@pragma('vm:entry-point')
void backgroundDispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      await Firebase.initializeApp();
      final prefs = await SharedPreferences.getInstance();
      final db = await AppDatabase.open();
      final info = await PackageInfo.fromPlatform();
      final c = ProviderContainer(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          databaseProvider.overrideWithValue(db),
          appVersionProvider.overrideWithValue(
            '${info.version}+${info.buildNumber}',
          ),
        ],
      );
      await c.read(healthSyncProvider).syncIfDue(force: true);
      await c.read(outboxProvider).flush();
      c.dispose();
      return true;
    } catch (_) {
      return true; // never loop on failures; the next run tries again
    }
  });
}

Future<void> initBackgroundSync() async {
  await Workmanager().initialize(backgroundDispatcher);
  await Workmanager().registerPeriodicTask(
    _taskName,
    _taskName,
    frequency: const Duration(hours: 6),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    constraints: Constraints(networkType: NetworkType.connected),
  );
}

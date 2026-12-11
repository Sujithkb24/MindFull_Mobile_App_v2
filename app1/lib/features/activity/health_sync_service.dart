import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:health/health.dart';
import 'package:sqflite_sqlcipher/sqflite.dart' show ConflictAlgorithm;

import '../../core/data/repositories.dart';
import '../../core/network/failures.dart';
import '../../core/providers.dart';

class DayHealth {
  const DayHealth({
    required this.date,
    this.steps,
    this.sleepMinutes,
    this.distanceMeters,
    this.activeCalories,
    this.totalCalories,
    this.floors,
    this.workoutMinutes,
    this.averageHeartRate,
    this.restingHeartRate,
    this.averageSpeed,
    this.workouts = const [],
  });

  final String date;
  final int? steps, sleepMinutes, distanceMeters, floors, workoutMinutes;
  final double? activeCalories, totalCalories, averageHeartRate;
  final double? restingHeartRate, averageSpeed;
  final List<Map<String, dynamic>> workouts;

  Map<String, dynamic> toBody() => {
    if (steps != null) 'steps': steps,
    if (sleepMinutes != null) 'sleepTotalMinutes': sleepMinutes,
    'source': 'health_connect',
  };

  Map<String, dynamic> toMetricsJson() => {
    'distanceMeters': distanceMeters,
    'activeCalories': activeCalories,
    'totalCalories': totalCalories,
    'floors': floors,
    'workoutMinutes': workoutMinutes,
    'averageHeartRate': averageHeartRate,
    'restingHeartRate': restingHeartRate,
    'averageSpeed': averageSpeed,
    'workouts': workouts,
  };

  String get hash =>
      base64Url.encode(utf8.encode('${steps ?? '-'}|${sleepMinutes ?? '-'}'));

  factory DayHealth.fromLocal(Map<String, Object?> row) {
    final rawMetrics = row['metrics_json'];
    final metrics = rawMetrics is String
        ? Map<String, dynamic>.from(jsonDecode(rawMetrics) as Map)
        : <String, dynamic>{};
    final rawWorkouts = metrics['workouts'];
    return DayHealth(
      date: row['date'] as String,
      steps: row['steps'] as int?,
      sleepMinutes: row['sleep_minutes'] as int?,
      distanceMeters: metrics['distanceMeters'] as int?,
      activeCalories: (metrics['activeCalories'] as num?)?.toDouble(),
      totalCalories: (metrics['totalCalories'] as num?)?.toDouble(),
      floors: metrics['floors'] as int?,
      workoutMinutes: metrics['workoutMinutes'] as int?,
      averageHeartRate: (metrics['averageHeartRate'] as num?)?.toDouble(),
      restingHeartRate: (metrics['restingHeartRate'] as num?)?.toDouble(),
      averageSpeed: (metrics['averageSpeed'] as num?)?.toDouble(),
      workouts: rawWorkouts is List
          ? rawWorkouts
                .whereType<Map>()
                .map((workout) => Map<String, dynamic>.from(workout))
                .toList()
          : const [],
    );
  }
}

class HealthState {
  const HealthState({
    this.connected = false,
    this.available = true,
    this.today,
    this.days = const [],
    this.historyAvailable = false,
    this.historyAuthorized = false,
    this.historySyncing = false,
    this.allActivityPermissionsGranted = false,
  });

  final bool connected, available;
  final bool historyAvailable, historyAuthorized;
  final bool historySyncing;
  final bool allActivityPermissionsGranted;
  final DayHealth? today;
  final List<DayHealth> days;
}

String ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

@visibleForTesting
Iterable<(DateTime, DateTime)> healthHistoryMonthChunks(
  DateTime start,
  DateTime end,
) sync* {
  var chunkStart = start;
  while (chunkStart.isBefore(end)) {
    final nextMonth = DateTime(chunkStart.year, chunkStart.month + 1);
    final chunkEnd = nextMonth.isBefore(end) ? nextMonth : end;
    yield (chunkStart, chunkEnd);
    chunkStart = chunkEnd;
  }
}

@visibleForTesting
Map<String, Object?>? healthRecommendationMetrics(
  Iterable<DayHealth> days, {
  required DateTime now,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final firstDate = ymd(today.subtract(const Duration(days: 6)));
  final lastDate = ymd(today);
  final recent = days
      .where((day) => day.date.compareTo(firstDate) >= 0)
      .where((day) => day.date.compareTo(lastDate) <= 0)
      .toList();
  final daysWithData = recent
      .where(
        (day) =>
            day.steps != null ||
            day.activeCalories != null ||
            day.totalCalories != null ||
            day.distanceMeters != null ||
            day.workoutMinutes != null ||
            day.sleepMinutes != null,
      )
      .length;
  if (daysWithData == 0) return null;

  double? average(Iterable<num?> values) {
    final present = values.whereType<num>().toList();
    if (present.isEmpty) return null;
    return present.reduce((sum, value) => sum + value) / present.length;
  }

  final avgSteps = average(recent.map((day) => day.steps));
  final avgActiveCalories = average(recent.map((day) => day.activeCalories));
  final avgTotalCalories = average(recent.map((day) => day.totalCalories));
  final avgDistanceMeters = average(recent.map((day) => day.distanceMeters));
  final avgWorkoutMinutes = average(recent.map((day) => day.workoutMinutes));
  final avgSleepMinutes = average(recent.map((day) => day.sleepMinutes));

  return {
    'periodDays': 7,
    'daysWithData': daysWithData,
    if (avgSteps != null) 'avgSteps': avgSteps.round(),
    if (avgActiveCalories != null)
      'avgActiveCalories': double.parse(avgActiveCalories.toStringAsFixed(1)),
    if (avgTotalCalories != null)
      'avgTotalCalories': double.parse(avgTotalCalories.toStringAsFixed(1)),
    if (avgDistanceMeters != null)
      'avgDistanceMeters': avgDistanceMeters.round(),
    if (avgWorkoutMinutes != null)
      'avgWorkoutMinutes': avgWorkoutMinutes.round(),
    if (avgSleepMinutes != null)
      'avgSleepMinutes': double.parse(avgSleepMinutes.toStringAsFixed(1)),
  };
}

const _types = [
  HealthDataType.STEPS,
  HealthDataType.SLEEP_SESSION,
  HealthDataType.DISTANCE_DELTA,
  HealthDataType.ACTIVE_ENERGY_BURNED,
  HealthDataType.TOTAL_CALORIES_BURNED,
  HealthDataType.FLIGHTS_CLIMBED,
  HealthDataType.HEART_RATE,
  HealthDataType.RESTING_HEART_RATE,
  HealthDataType.SPEED,
  HealthDataType.WORKOUT,
];

const _aggregatedTypes = [
  HealthDataType.STEPS,
  HealthDataType.DISTANCE_DELTA,
  HealthDataType.ACTIVE_ENERGY_BURNED,
  HealthDataType.TOTAL_CALORIES_BURNED,
];

const _rawTypes = [
  HealthDataType.SLEEP_SESSION,
  HealthDataType.FLIGHTS_CLIMBED,
  HealthDataType.HEART_RATE,
  HealthDataType.RESTING_HEART_RATE,
  HealthDataType.SPEED,
  HealthDataType.WORKOUT,
];

class _DailyBuilder {
  int? steps, sleepMinutes, distanceMeters, floors, workoutMinutes;
  double? activeCalories, totalCalories;
  final heartRates = <double>[];
  final restingHeartRates = <double>[];
  final speeds = <double>[];
  final workouts = <Map<String, dynamic>>[];

  DayHealth build(String date) => DayHealth(
    date: date,
    steps: steps,
    sleepMinutes: sleepMinutes,
    distanceMeters: distanceMeters,
    activeCalories: activeCalories,
    totalCalories: totalCalories,
    floors: floors,
    workoutMinutes: workoutMinutes,
    averageHeartRate: _mean(heartRates),
    restingHeartRate: _mean(restingHeartRates),
    averageSpeed: _mean(speeds),
    workouts: workouts,
  );
}

double? _mean(List<double> values) => values.isEmpty
    ? null
    : values.reduce((total, value) => total + value) / values.length;

class HealthSyncService {
  HealthSyncService(this.ref);
  final Ref ref;
  final _health = Health();
  bool _configured = false;
  bool _running = false;
  bool _historySyncing = false;
  Future<void>? _historySync;

  static const _connectedKey = 'healthConnected';
  static const _lastSyncKey = 'healthLastSync';

  Future<void> _cfg() async {
    if (_configured) return;
    await _health.configure();
    _configured = true;
  }

  bool get isConnected =>
      ref.read(prefsProvider).getBool(_connectedKey) ?? false;
  bool get isHistorySyncing => _historySyncing;

  Future<bool> available() async {
    try {
      await _cfg();
      final status = await _health.getHealthConnectSdkStatus();
      return status == HealthConnectSdkStatus.sdkAvailable;
    } catch (error, stackTrace) {
      developer.log(
        'Could not check Health Connect availability.',
        error: error,
        stackTrace: stackTrace,
        name: 'HealthSyncService',
      );
      return false;
    }
  }

  Future<void> installProvider() async {
    await _cfg();
    await _health.installHealthConnect();
  }

  Future<Set<HealthDataType>> grantedTypes() async {
    await _cfg();
    final granted = <HealthDataType>{};
    for (final type in _types) {
      if (await _health.hasPermissions(
            [type],
            permissions: [HealthDataAccess.READ],
          ) ??
          false) {
        granted.add(type);
      }
    }
    return granted;
  }

  Future<bool> hasPermissions() async => (await grantedTypes()).isNotEmpty;

  Future<bool> historyAccessAvailable() async {
    await _cfg();
    return _health.isHealthDataHistoryAvailable();
  }

  Future<bool> historyAccessGranted() async {
    await _cfg();
    return _health.isHealthDataHistoryAuthorized();
  }

  Future<bool> connect() async {
    if (!await available()) return false;
    final current = await grantedTypes();
    final missing = _types.where((type) => !current.contains(type)).toList();
    if (missing.isNotEmpty) {
      await _health.requestAuthorization(
        missing,
        permissions: List.filled(missing.length, HealthDataAccess.READ),
      );
    }
    if (!await hasPermissions()) return false;
    await ref.read(prefsProvider).setBool(_connectedKey, true);
    final historyAvailable = await historyAccessAvailable();
    final historyAuthorized = historyAvailable && await historyAccessGranted();
    final now = DateTime.now();
    await _runHistoryBackfill(
      requestHistoryAccess: false,
      startOverride: now.subtract(const Duration(days: 29)),
    );
    ref.invalidate(healthStateProvider);
    if (historyAuthorized) {
      unawaited(
        _runHistoryBackfill(requestHistoryAccess: false).catchError((
          Object error,
          StackTrace stackTrace,
        ) {
          developer.log(
            'Could not load Health Connect history in the background.',
            error: error,
            stackTrace: stackTrace,
            name: 'HealthSyncService',
          );
        }),
      );
    }
    return true;
  }

  Future<void> disconnect() async {
    await ref.read(prefsProvider).setBool(_connectedKey, false);
    try {
      await _health.revokePermissions();
    } catch (error, stackTrace) {
      developer.log(
        'Could not revoke Health Connect permissions.',
        error: error,
        stackTrace: stackTrace,
        name: 'HealthSyncService',
      );
    }
    ref.invalidate(healthStateProvider);
  }

  Future<void> refreshHistory({bool requestHistoryAccess = false}) async {
    await _cfg();
    await _runHistoryBackfill(requestHistoryAccess: requestHistoryAccess);
  }

  Future<void> _runHistoryBackfill({
    required bool requestHistoryAccess,
    DateTime? startOverride,
  }) {
    final running = _historySync;
    if (running != null) return running;

    final future = _performHistoryBackfill(
      requestHistoryAccess: requestHistoryAccess,
      startOverride: startOverride,
    );
    _historySync = future;
    return future;
  }

  Future<void> _performHistoryBackfill({
    required bool requestHistoryAccess,
    DateTime? startOverride,
  }) async {
    _historySyncing = true;
    ref.invalidate(healthStateProvider);
    try {
      await _backfill(
        requestHistoryAccess: requestHistoryAccess,
        startOverride: startOverride,
      );
    } finally {
      _historySync = null;
      _historySyncing = false;
      ref.invalidate(healthStateProvider);
    }
  }

  Future<void> _backfill({
    required bool requestHistoryAccess,
    DateTime? startOverride,
  }) async {
    final historyAvailable = await historyAccessAvailable();
    if (historyAvailable && requestHistoryAccess) {
      await _health.requestHealthDataHistoryAuthorization();
    }
    final historyAuthorized = historyAvailable && await historyAccessGranted();
    final now = DateTime.now();
    final start =
        startOverride ??
        (historyAuthorized
            ? DateTime(2000)
            : now.subtract(const Duration(days: 29)));
    final history = await _readActivityHistory(
      start,
      now,
      await grantedTypes(),
    );
    for (final day in history) {
      await _store(day);
    }

    final uploadFrom = ymd(now.subtract(const Duration(days: 29)));
    final candidates = history
        .where(
          (day) =>
              day.date.compareTo(uploadFrom) >= 0 &&
              (day.steps != null || day.sleepMinutes != null),
        )
        .toList();
    if (candidates.length > 30) {
      candidates.removeRange(0, candidates.length - 30);
    }
    final db = ref.read(databaseProvider).db;
    final uploadDays = <DayHealth>[];
    for (final day in candidates) {
      final row = await db.query(
        'health_daily_local',
        columns: ['uploaded_hash'],
        where: 'date=?',
        whereArgs: [day.date],
        limit: 1,
      );
      if (row.isEmpty || row.first['uploaded_hash'] != day.hash) {
        uploadDays.add(day);
      }
    }
    if (uploadDays.isNotEmpty) {
      await ref.read(reposProvider).queueBatch([
        for (final day in uploadDays) {'date': day.date, ...day.toBody()},
      ]);
      for (final day in uploadDays) {
        await db.update(
          'health_daily_local',
          {
            'uploaded_hash': day.hash,
            'uploaded_at': DateTime.now().millisecondsSinceEpoch,
          },
          where: 'date=?',
          whereArgs: [day.date],
        );
      }
    }
    await ref
        .read(prefsProvider)
        .setInt(_lastSyncKey, DateTime.now().millisecondsSinceEpoch);
  }

  Future<List<DayHealth>> _readActivityHistory(
    DateTime start,
    DateTime end,
    Set<HealthDataType> granted,
  ) async {
    final buckets = <String, _DailyBuilder>{};
    _DailyBuilder bucket(String date) =>
        buckets.putIfAbsent(date, _DailyBuilder.new);

    for (final (aggregateStart, aggregateEnd) in healthHistoryMonthChunks(
      start,
      end,
    )) {
      for (final type in _aggregatedTypes) {
        if (!granted.contains(type)) continue;
        try {
          final points = await _health.getHealthIntervalDataFromTypes(
            startDate: aggregateStart,
            endDate: aggregateEnd,
            types: [type],
            interval: const Duration(days: 1).inSeconds,
          );
          for (final point in points) {
            if (point.value is! NumericHealthValue) continue;
            final value = (point.value as NumericHealthValue).numericValue;
            final day = bucket(ymd(point.dateFrom));
            switch (type) {
              case HealthDataType.STEPS:
                day.steps = value.round();
              case HealthDataType.DISTANCE_DELTA:
                day.distanceMeters = value.round();
              case HealthDataType.ACTIVE_ENERGY_BURNED:
                day.activeCalories = value.toDouble();
              case HealthDataType.TOTAL_CALORIES_BURNED:
                day.totalCalories = value.toDouble();
              default:
                break;
            }
          }
        } catch (error, stackTrace) {
          developer.log(
            'Could not read aggregated ${type.name} history.',
            error: error,
            stackTrace: stackTrace,
            name: 'HealthSyncService',
          );
        }
      }
    }

    final rawTypes = _rawTypes.where(granted.contains).toList();
    final sleepByWakeDate = <String, int>{};
    final seenRecords = <String>{};
    for (final (chunkStart, chunkEnd) in healthHistoryMonthChunks(start, end)) {
      if (rawTypes.isEmpty) break;
      final rawResults = await Future.wait([
        for (final type in rawTypes) _readType(type, chunkStart, chunkEnd),
      ]);
      for (final points in rawResults) {
        for (final point in points) {
          final key =
              '${point.type.name}|${point.dateFrom.millisecondsSinceEpoch}|${point.dateTo.millisecondsSinceEpoch}|${point.value}';
          if (!seenRecords.add(key)) continue;
          if (point.type == HealthDataType.SLEEP_SESSION) {
            final wakeDate = ymd(point.dateTo);
            final minutes = point.dateTo.difference(point.dateFrom).inMinutes;
            if (minutes > (sleepByWakeDate[wakeDate] ?? 0)) {
              sleepByWakeDate[wakeDate] = minutes;
            }
            continue;
          }

          final day = bucket(ymd(point.dateFrom));
          if (point.type == HealthDataType.WORKOUT) {
            final minutes = point.dateTo.difference(point.dateFrom).inMinutes;
            if (minutes <= 0) continue;
            final value = point.value;
            final workout = value is WorkoutHealthValue ? value : null;
            day.workoutMinutes = (day.workoutMinutes ?? 0) + minutes;
            day.workouts.add({
              'type': workout?.workoutActivityType.name ?? 'OTHER',
              'minutes': minutes,
              'distanceMeters': workout?.totalDistance,
              'calories': workout?.totalEnergyBurned,
              'steps': workout?.totalSteps,
              'startedAt': point.dateFrom.toIso8601String(),
            });
          } else if (point.value is NumericHealthValue) {
            final value = (point.value as NumericHealthValue).numericValue
                .toDouble();
            switch (point.type) {
              case HealthDataType.FLIGHTS_CLIMBED:
                day.floors = (day.floors ?? 0) + value.round();
              case HealthDataType.HEART_RATE:
                day.heartRates.add(value);
              case HealthDataType.RESTING_HEART_RATE:
                day.restingHeartRates.add(value);
              case HealthDataType.SPEED:
                if (value > 0) day.speeds.add(value);
              default:
                break;
            }
          }
        }
      }
    }
    for (final entry in sleepByWakeDate.entries) {
      bucket(entry.key).sleepMinutes = entry.value;
    }

    return buckets.entries
        .map((entry) => entry.value.build(entry.key))
        .where(_hasData)
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
  }

  Future<List<HealthDataPoint>> _readType(
    HealthDataType type,
    DateTime start,
    DateTime end,
  ) async {
    try {
      return await _health.getHealthDataFromTypes(
        types: [type],
        startTime: start,
        endTime: end,
      );
    } catch (error, stackTrace) {
      developer.log(
        'Could not read ${type.name} history.',
        error: error,
        stackTrace: stackTrace,
        name: 'HealthSyncService',
      );
      return [];
    }
  }

  bool _hasData(DayHealth day) =>
      day.steps != null ||
      day.sleepMinutes != null ||
      day.distanceMeters != null ||
      day.activeCalories != null ||
      day.totalCalories != null ||
      day.floors != null ||
      day.workoutMinutes != null ||
      day.averageHeartRate != null ||
      day.restingHeartRate != null ||
      day.averageSpeed != null;

  Future<void> _store(DayHealth day) async {
    final db = ref.read(databaseProvider).db;
    await db.insert('health_daily_local', {
      'date': day.date,
      'steps': day.steps,
      'sleep_minutes': day.sleepMinutes,
      'metrics_json': jsonEncode(day.toMetricsJson()),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    await db.update(
      'health_daily_local',
      {
        'steps': day.steps,
        'sleep_minutes': day.sleepMinutes,
        'metrics_json': jsonEncode(day.toMetricsJson()),
      },
      where: 'date=?',
      whereArgs: [day.date],
    );
  }

  /// Syncs yesterday and today when the last sync is older than 30 minutes.
  Future<void> syncIfDue({bool force = false, bool onlyToday = false}) async {
    if (_running || !isConnected) return;
    final prefs = ref.read(prefsProvider);
    final last = prefs.getInt(_lastSyncKey) ?? 0;
    final due =
        DateTime.now().millisecondsSinceEpoch - last >
        const Duration(minutes: 30).inMilliseconds;
    if (!force && !due) return;
    final granted = await grantedTypes();
    if (granted.isEmpty) return;
    _running = true;
    try {
      final now = DateTime.now();
      final dates = onlyToday
          ? [now]
          : [now.subtract(const Duration(days: 1)), now];
      final db = ref.read(databaseProvider).db;
      for (final date in dates) {
        final start = DateTime(date.year, date.month, date.day);
        final days = await _readActivityHistory(
          start,
          start.add(const Duration(days: 1)),
          granted,
        );
        final day = days.firstOrNull ?? DayHealth(date: ymd(date));
        if (!_hasData(day)) continue;
        await _store(day);
        if (day.steps == null && day.sleepMinutes == null) continue;
        final row = await db.query(
          'health_daily_local',
          columns: ['uploaded_hash'],
          where: 'date=?',
          whereArgs: [day.date],
          limit: 1,
        );
        if (row.isNotEmpty && row.first['uploaded_hash'] == day.hash) continue;
        await ref
            .read(reposProvider)
            .queueDaily(day.date, day.toBody(), day.hash);
        await db.update(
          'health_daily_local',
          {
            'uploaded_hash': day.hash,
            'uploaded_at': DateTime.now().millisecondsSinceEpoch,
          },
          where: 'date=?',
          whereArgs: [day.date],
        );
      }
      await prefs.setInt(_lastSyncKey, DateTime.now().millisecondsSinceEpoch);
      ref.invalidate(healthStateProvider);
    } on ForbiddenFailure {
      await prefs.setBool(_connectedKey, false);
    } catch (error, stackTrace) {
      developer.log(
        'Could not sync current Health Connect data.',
        error: error,
        stackTrace: stackTrace,
        name: 'HealthSyncService',
      );
    } finally {
      _running = false;
    }
  }

  Future<List<DayHealth>> localHistory() async {
    final rows = await ref
        .read(databaseProvider)
        .db
        .query('health_daily_local', orderBy: 'date ASC');
    return rows.map(DayHealth.fromLocal).toList();
  }

  Future<Map<String, Object?>?> recommendationMetrics() async {
    final now = DateTime.now();
    final firstDate = ymd(
      DateTime(now.year, now.month, now.day).subtract(const Duration(days: 6)),
    );
    final rows = await ref
        .read(databaseProvider)
        .db
        .query(
          'health_daily_local',
          where: 'date>=?',
          whereArgs: [firstDate],
          orderBy: 'date ASC',
        );
    return healthRecommendationMetrics(rows.map(DayHealth.fromLocal), now: now);
  }
}

final healthSyncProvider = Provider<HealthSyncService>(
  (ref) => HealthSyncService(ref),
);

final healthStateProvider = FutureProvider<HealthState>((ref) async {
  final service = ref.read(healthSyncProvider);
  final available = await service.available();
  final granted = available ? await service.grantedTypes() : <HealthDataType>{};
  final historyAvailable = available
      ? await service.historyAccessAvailable()
      : false;
  final historyAuthorized = historyAvailable
      ? await service.historyAccessGranted()
      : false;
  final days = await service.localHistory();
  final today = days
      .where((day) => day.date == ymd(DateTime.now()))
      .firstOrNull;
  return HealthState(
    connected: service.isConnected && available && granted.isNotEmpty,
    available: available,
    today: today,
    days: days,
    historyAvailable: historyAvailable,
    historyAuthorized: historyAuthorized,
    historySyncing: service.isHistorySyncing,
    allActivityPermissionsGranted: _types.every(granted.contains),
  );
});

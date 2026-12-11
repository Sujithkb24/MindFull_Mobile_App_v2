import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mindfull_app/features/activity/health_sync_service.dart';

void main() {
  test('Health Connect history queries use contiguous month-sized ranges', () {
    final ranges = healthHistoryMonthChunks(
      DateTime(2026, 1, 15, 12),
      DateTime(2026, 3, 2),
    ).toList();

    expect(ranges, [
      (DateTime(2026, 1, 15, 12), DateTime(2026, 2)),
      (DateTime(2026, 2), DateTime(2026, 3)),
      (DateTime(2026, 3), DateTime(2026, 3, 2)),
    ]);
  });

  test(
    'recommendation health summary uses only the last seven calendar days',
    () {
      final summary = healthRecommendationMetrics([
        const DayHealth(
          date: '2026-12-03',
          steps: 6000,
          activeCalories: 250,
          distanceMeters: 3000,
          sleepMinutes: 420,
        ),
        const DayHealth(date: '2026-12-02', steps: 4000, activeCalories: 350),
        const DayHealth(date: '2026-11-26', steps: 20000, activeCalories: 900),
      ], now: DateTime(2026, 12, 3, 17));

      expect(summary, {
        'periodDays': 7,
        'daysWithData': 2,
        'avgSteps': 5000,
        'avgActiveCalories': 300.0,
        'avgDistanceMeters': 3000,
        'avgSleepMinutes': 420.0,
      });
    },
  );

  test(
    'recommendation health summary is absent when there is no activity data',
    () {
      expect(
        healthRecommendationMetrics(const [], now: DateTime(2026, 12, 3)),
        isNull,
      );
    },
  );

  test('Health Connect payload uses the API sleep field name', () {
    final body = const DayHealth(
      date: '2026-12-03',
      steps: 4200,
      sleepMinutes: 390,
    ).toBody();

    expect(body, {
      'steps': 4200,
      'sleepTotalMinutes': 390,
      'source': 'health_connect',
    });
  });

  test('Health Connect can upload sleep without inventing steps', () {
    final body = const DayHealth(
      date: '2026-12-03',
      sleepMinutes: 390,
    ).toBody();

    expect(body, {'sleepTotalMinutes': 390, 'source': 'health_connect'});
    expect(body, isNot(contains('steps')));
  });

  test('expanded activity metrics remain device-only', () {
    final day = const DayHealth(
      date: '2026-12-03',
      steps: 4200,
      sleepMinutes: 390,
      distanceMeters: 3200,
      activeCalories: 210,
      totalCalories: 1800,
      floors: 7,
      workoutMinutes: 25,
      averageHeartRate: 82,
      restingHeartRate: 62,
      averageSpeed: 1.4,
    );

    expect(day.toBody(), {
      'steps': 4200,
      'sleepTotalMinutes': 390,
      'source': 'health_connect',
    });
    expect(day.toMetricsJson()['distanceMeters'], 3200);
    expect(day.toMetricsJson()['activeCalories'], 210);

    final restored = DayHealth.fromLocal({
      'date': day.date,
      'steps': day.steps,
      'sleep_minutes': day.sleepMinutes,
      'metrics_json': jsonEncode(day.toMetricsJson()),
    });
    expect(restored.distanceMeters, 3200);
    expect(restored.averageSpeed, 1.4);
  });
}

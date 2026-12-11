import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/network/failures.dart';
import '../../core/ui/components.dart';
import '../../core/ui/failure_message.dart';
import '../../core/ui/tokens.dart';
import 'health_sync_service.dart';

final _goalsProvider = FutureProvider.autoDispose<Map<String, dynamic>>((
  ref,
) async {
  try {
    return await ref.read(reposProvider).activityGoals();
  } catch (_) {
    return {};
  }
});

final _insightsProvider = FutureProvider.autoDispose<List<dynamic>>((
  ref,
) async {
  try {
    return await ref.read(reposProvider).activityInsights();
  } catch (_) {
    return [];
  }
});

enum _Metric {
  steps,
  distance,
  activeCalories,
  totalCalories,
  exerciseMinutes,
  pace,
  heartRate,
  restingHeartRate,
  floors,
  sleep,
}

extension on _Metric {
  String get labelKey => switch (this) {
    _Metric.steps => 'metric_steps',
    _Metric.distance => 'metric_distance',
    _Metric.activeCalories => 'metric_active_calories',
    _Metric.totalCalories => 'metric_total_calories',
    _Metric.exerciseMinutes => 'metric_exercise_minutes',
    _Metric.pace => 'metric_pace',
    _Metric.heartRate => 'metric_heart_rate',
    _Metric.restingHeartRate => 'metric_resting_heart_rate',
    _Metric.floors => 'metric_floors',
    _Metric.sleep => 'metric_sleep',
  };

  IconData get icon => switch (this) {
    _Metric.steps => LucideIcons.footprints,
    _Metric.distance => LucideIcons.route,
    _Metric.activeCalories || _Metric.totalCalories => LucideIcons.flame,
    _Metric.exerciseMinutes => LucideIcons.timer,
    _Metric.pace => LucideIcons.gauge,
    _Metric.heartRate || _Metric.restingHeartRate => LucideIcons.heartPulse,
    _Metric.floors => Icons.stairs,
    _Metric.sleep => LucideIcons.moon,
  };

  double? value(DayHealth day) => switch (this) {
    _Metric.steps => day.steps?.toDouble(),
    _Metric.distance =>
      day.distanceMeters == null ? null : day.distanceMeters! / 1000,
    _Metric.activeCalories => day.activeCalories,
    _Metric.totalCalories => day.totalCalories,
    _Metric.exerciseMinutes => day.workoutMinutes?.toDouble(),
    _Metric.pace =>
      day.averageSpeed == null || day.averageSpeed! <= 0
          ? null
          : 1000 / day.averageSpeed! / 60,
    _Metric.heartRate => day.averageHeartRate,
    _Metric.restingHeartRate => day.restingHeartRate,
    _Metric.floors => day.floors?.toDouble(),
    _Metric.sleep => day.sleepMinutes?.toDouble(),
  };

  String format(BuildContext context, double? number) {
    if (number == null) return '—';
    return switch (this) {
      _Metric.steps || _Metric.floors => number.round().toString(),
      _Metric.exerciseMinutes => '${number.round()} min',
      _Metric.distance => '${number.toStringAsFixed(2)} km',
      _Metric.activeCalories ||
      _Metric.totalCalories => '${number.round()} kcal',
      _Metric.pace => '${number.toStringAsFixed(1)} min/km',
      _Metric.heartRate || _Metric.restingHeartRate => '${number.round()} bpm',
      _Metric.sleep => '${(number / 60).toStringAsFixed(1)} h',
    };
  }
}

const _metrics = _Metric.values;

class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({super.key});
  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends ConsumerState<ActivityScreen> {
  bool _busy = false;
  int _rangeDays = 7;
  _Metric _selectedMetric = _Metric.steps;

  Future<void> _connect() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        content: Text(context.tr('health_rationale')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('continue')),
          ),
        ],
      ),
    );
    if (go != true) return;
    setState(() => _busy = true);
    try {
      final service = ref.read(healthSyncProvider);
      if (!await service.available()) {
        if (mounted) showSnack(context, context.tr('health_unavailable'));
        return;
      }
      final connected = await service.connect();
      if (!connected && mounted) {
        showSnack(context, context.tr('health_permission_denied'));
      }
      ref.invalidate(healthStateProvider);
    } on ForbiddenFailure catch (error) {
      if (mounted) showSnack(context, failureMessage(context, error));
    } catch (error, stackTrace) {
      developer.log(
        'Could not connect to Health Connect.',
        error: error,
        stackTrace: stackTrace,
        name: 'ActivityScreen',
      );
      if (mounted) showSnack(context, context.tr('generic_error'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _installProvider() async {
    setState(() => _busy = true);
    try {
      await ref.read(healthSyncProvider).installProvider();
    } catch (error) {
      if (mounted) showSnack(context, failureMessage(context, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _syncNow({bool requestHistoryAccess = false}) async {
    setState(() => _busy = true);
    try {
      if (requestHistoryAccess) {
        await ref
            .read(healthSyncProvider)
            .refreshHistory(requestHistoryAccess: true);
      } else {
        await ref.read(healthSyncProvider).refreshHistory();
      }
    } catch (error) {
      if (mounted) showSnack(context, failureMessage(context, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<DayHealth> _inRange(List<DayHealth> days) {
    if (_rangeDays == 0) return days;
    final start = DateTime.now().subtract(Duration(days: _rangeDays - 1));
    final firstDate = ymd(DateTime(start.year, start.month, start.day));
    return days.where((day) => day.date.compareTo(firstDate) >= 0).toList();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(healthStateProvider);
    final goals = ref.watch(_goalsProvider).asData?.value ?? const {};
    final insights = ref.watch(_insightsProvider).asData?.value ?? const [];
    final stepGoal = (goals['dailySteps'] ?? goals['steps'] ?? 6000) as num;
    final sleepGoal = (goals['sleepHours'] ?? 7.5) as num;

    return AppScaffold(
      title: context.tr('activity'),
      showBack: true,
      padBottomForNav: true,
      child: state.when(
        loading: () => const Padding(
          padding: EdgeInsets.only(top: 32),
          child: LinearProgressIndicator(),
        ),
        error: (error, _) =>
            ErrorState(onRetry: () => ref.invalidate(healthStateProvider)),
        data: (health) {
          if (!health.available) {
            return Column(
              children: [
                const SizedBox(height: 16),
                SoftCard(
                  tint: Tint.butter,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('install_health'),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 12),
                      PrimaryButton(
                        label: context.tr('install_health'),
                        loading: _busy,
                        onPressed: _busy ? null : _installProvider,
                      ),
                    ],
                  ),
                ),
              ],
            );
          }

          final selectedDays = _inRange(health.days);
          final metric = _selectedMetric.value(
            selectedDays.isEmpty
                ? health.today ?? const DayHealth(date: '')
                : selectedDays.last,
          );
          final activeMetric = metric != null
              ? _selectedMetric
              : _metrics.firstWhere(
                  (candidate) =>
                      selectedDays.any((day) => candidate.value(day) != null),
                  orElse: () => _selectedMetric,
                );
          final hasData = health.days.isNotEmpty;
          final steps = health.today?.steps ?? 0;
          final todayLabel = health.today?.date ?? ymd(DateTime.now());
          final recentWorkouts = [
            for (final day in health.days.reversed)
              for (final workout in day.workouts.reversed)
                {'date': day.date, 'workout': workout},
          ].take(8);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),
              if (health.historySyncing) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 8),
                Text(context.tr('health_history_syncing')),
                const SizedBox(height: 12),
              ],
              if (!health.connected)
                SoftCard(
                  tint: Tint.sage,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('health_rationale'),
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 16),
                      PrimaryButton(
                        label: context.tr('connect_health'),
                        loading: _busy,
                        onPressed: _connect,
                      ),
                    ],
                  ),
                )
              else ...[
                if (!health.allActivityPermissionsGranted)
                  SoftCard(
                    tint: Tint.butter,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(context.tr('health_permissions_partial')),
                        const SizedBox(height: 12),
                        SecondaryButton(
                          label: context.tr('health_update_access'),
                          onPressed: _busy ? null : _connect,
                        ),
                      ],
                    ),
                  ),
                if (health.historyAvailable && !health.historyAuthorized) ...[
                  const SizedBox(height: 10),
                  SoftCard(
                    tint: Tint.lavender,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(context.tr('health_history_limited')),
                        const SizedBox(height: 12),
                        SecondaryButton(
                          label: context.tr('health_load_history'),
                          onPressed: _busy
                              ? null
                              : () => _syncNow(requestHistoryAccess: true),
                        ),
                      ],
                    ),
                  ),
                ],
                if (!hasData)
                  SoftCard(
                    tint: Tint.butter,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr('health_no_data'),
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                        const SizedBox(height: 12),
                        SecondaryButton(
                          label: context.tr('sync_health'),
                          icon: LucideIcons.refreshCw,
                          onPressed: _busy || health.historySyncing
                              ? null
                              : () => _syncNow(),
                        ),
                      ],
                    ),
                  ),
                if (!hasData) const SizedBox(height: 16),
                if (health.today?.steps != null) ...[
                  Center(
                    child: StatRing(
                      size: 152,
                      value: stepGoal == 0 ? 0 : steps / stepGoal,
                      centre: '$steps',
                      caption: context.tr('steps_today'),
                    ),
                  ),
                  if (steps < stepGoal * 0.5)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Center(
                        child: Text(
                          context.tr('short_walk'),
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                ],
                Text(
                  '${context.tr('health_today')}: $todayLabel',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final width = (constraints.maxWidth - 10) / 2;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final item in _metrics.where(
                          (candidate) => health.days.any(
                            (day) => candidate.value(day) != null,
                          ),
                        ))
                          SizedBox(
                            width: width,
                            child: SoftCard(
                              onTap: () =>
                                  setState(() => _selectedMetric = item),
                              tint: item == activeMetric
                                  ? Tint.sage
                                  : Tint.lavender,
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(item.icon, size: 20),
                                  const SizedBox(height: 8),
                                  Text(
                                    item.format(
                                      context,
                                      item.value(
                                        health.today ??
                                            const DayHealth(date: ''),
                                      ),
                                    ),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleLarge,
                                  ),
                                  Text(
                                    context.tr(item.labelKey),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 18),
                SectionTitle(context.tr('health_trends')),
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    for (final range in const [7, 30, 90, 0])
                      ChoiceChip(
                        label: Text(
                          range == 0
                              ? context.tr('health_all_time')
                              : context.tr('health_days', {
                                  'n': range.toString(),
                                }),
                        ),
                        selected: _rangeDays == range,
                        onSelected: (_) => setState(() => _rangeDays = range),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                _TrendCard(metric: activeMetric, days: selectedDays),
                const SizedBox(height: 10),
                Text(
                  context.tr('health_metrics_note'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (health.today?.steps != null && steps < stepGoal * 0.5) ...[
                  const SizedBox(height: 12),
                  Text(
                    context.tr('short_walk'),
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ],
                const SizedBox(height: 20),
                if (health.days.any((day) => day.workouts.isNotEmpty)) ...[
                  SectionTitle(context.tr('health_recent_workouts')),
                  for (final recent in recentWorkouts) ...[
                    SoftCard(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          const Icon(Icons.fitness_center),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '${(recent['workout'] as Map)['type'].toString().toLowerCase().replaceAll('_', ' ')} · ${(recent['workout'] as Map)['minutes']} ${context.tr('metric_exercise_minutes')}',
                              style: Theme.of(context).textTheme.bodyLarge,
                            ),
                          ),
                          Text(recent['date'] as String),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
                _GoalsCard(
                  stepGoal: stepGoal.toInt(),
                  sleepGoal: sleepGoal.toDouble(),
                ),
                for (final insight in insights.whereType<Map>()) ...[
                  const SizedBox(height: 12),
                  SoftCard(
                    tint: Tint.lavender,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            (insight['text'] ?? insight['message'] ?? '')
                                .toString(),
                            style: Theme.of(context).textTheme.bodyLarge,
                          ),
                        ),
                        IconButton(
                          tooltip: context.tr('done'),
                          icon: const Icon(LucideIcons.x),
                          onPressed: () async {
                            await ref
                                .read(reposProvider)
                                .dismissInsight(insight['id'].toString());
                            ref.invalidate(_insightsProvider);
                          },
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                SecondaryButton(
                  label: context.tr('sync_health'),
                  icon: LucideIcons.refreshCw,
                  onPressed: _busy ? null : () => _syncNow(),
                ),
                const SizedBox(height: 8),
                SecondaryButton(
                  label: context.tr('disconnect'),
                  onPressed: () => ref.read(healthSyncProvider).disconnect(),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _TrendCard extends StatelessWidget {
  const _TrendCard({required this.metric, required this.days});
  final _Metric metric;
  final List<DayHealth> days;

  @override
  Widget build(BuildContext context) {
    final readings = [
      for (var index = 0; index < days.length; index++)
        if (metric.value(days[index]) != null)
          FlSpot(index.toDouble(), metric.value(days[index])!),
    ];
    if (readings.isEmpty) {
      return SoftCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 28),
          child: Center(
            child: Text(
              context.tr('health_no_metric_history'),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    final color = accent(context);
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(12, 16, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr(metric.labelKey),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 220,
            child: LineChart(
              LineChartData(
                minX: 0,
                maxX: math.max(1, days.length - 1).toDouble(),
                minY: 0,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: _interval(readings),
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: color.withValues(alpha: 0.12),
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  leftTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      interval: math.max(1, days.length ~/ 5).toDouble(),
                      getTitlesWidget: (value, _) {
                        final index = value.round();
                        if (index < 0 || index >= days.length) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            days[index].date.substring(5),
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipItems: (spots) => [
                      for (final spot in spots)
                        LineTooltipItem(
                          '${days[spot.x.round()].date}\n${metric.format(context, spot.y)}',
                          TextStyle(
                            color: Theme.of(
                              context,
                            ).colorScheme.onInverseSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: readings,
                    isCurved: true,
                    barWidth: 3,
                    color: color,
                    dotData: FlDotData(show: readings.length == 1),
                    belowBarData: BarAreaData(
                      show: true,
                      color: color.withValues(alpha: 0.1),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  double _interval(List<FlSpot> spots) {
    final maxY = spots.map((spot) => spot.y).reduce(math.max);
    if (maxY <= 10) return 2;
    if (maxY <= 100) return 20;
    if (maxY <= 1000) return 200;
    return maxY / 5;
  }
}

class _GoalsCard extends ConsumerStatefulWidget {
  const _GoalsCard({required this.stepGoal, required this.sleepGoal});
  final int stepGoal;
  final double sleepGoal;
  @override
  ConsumerState<_GoalsCard> createState() => _GoalsCardState();
}

class _GoalsCardState extends ConsumerState<_GoalsCard> {
  late int _steps = widget.stepGoal;
  late double _sleep = widget.sleepGoal;

  @override
  Widget build(BuildContext context) => SoftCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${context.tr('steps_today')}: $_steps',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        Slider(
          value: _steps.toDouble(),
          min: 2000,
          max: 20000,
          divisions: 36,
          onChanged: (value) =>
              setState(() => _steps = (value / 500).round() * 500),
        ),
        Text(
          '${context.tr('sleep_last_night')}: ${_sleep.toStringAsFixed(1)} h',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        Slider(
          value: _sleep,
          min: 5,
          max: 10,
          divisions: 10,
          onChanged: (value) => setState(() => _sleep = value),
        ),
        const SizedBox(height: 8),
        SecondaryButton(
          label: context.tr('save'),
          onPressed: () async {
            try {
              await ref.read(reposProvider).saveActivityGoals({
                'dailySteps': _steps,
                'sleepHours': _sleep,
              });
              ref.invalidate(_goalsProvider);
              if (context.mounted) showSnack(context, context.tr('save'));
            } catch (error) {
              if (context.mounted) {
                showSnack(context, failureMessage(context, error));
              }
            }
          },
        ),
      ],
    ),
  );
}

import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../core/auth/session_controller.dart';
import '../../core/auth/session_state.dart';
import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/network/failures.dart';
import '../../core/providers.dart';
import '../../core/support/helplines.dart';
import '../../core/ui/components.dart';
import '../../core/ui/failure_message.dart';
import '../../core/ui/tokens.dart';
import '../activity/health_sync_service.dart';

const recommendationCategories = ['youtube', 'spotify', 'books', 'activities'];

List<String> orderedRecommendationCategories(Map<String, dynamic> data) {
  const categoryByPreference = {
    'video': 'youtube',
    'audio': 'spotify',
    'book': 'books',
    'exercise': 'activities',
  };
  final personalization = data['personalization'];
  final preferences = personalization is Map
      ? personalization['preferences']
      : null;
  final types = preferences is Map
      ? preferences['contentTypes'] as List? ?? const []
      : const [];
  final preferred = types
      .map((type) => categoryByPreference[type])
      .whereType<String>()
      .toSet();
  return [
    ...types
        .map((type) => categoryByPreference[type])
        .whereType<String>()
        .toSet(),
    ...recommendationCategories.where(
      (category) => !preferred.contains(category),
    ),
  ];
}

class RecommendationsQuery extends Notifier<String> {
  @override
  String build() => '';
  void set(String value) => state = value;
}

final recommendationsQueryProvider =
    NotifierProvider.autoDispose<RecommendationsQuery, String>(
      RecommendationsQuery.new,
    );

final recommendationsProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
      final query = ref.watch(recommendationsQueryProvider);
      final session = ref.read(sessionProvider).asData?.value;
      final key = _healthRecommendationOptInKey(session);
      final optedIn =
          key != null && ref.read(prefsProvider).getBool(key) == true;
      final healthMetrics = optedIn
          ? await ref.read(healthSyncProvider).recommendationMetrics()
          : null;
      return ref
          .read(reposProvider)
          .recommendations(query: query, healthMetrics: healthMetrics);
    });

String? _healthRecommendationOptInKey(SessionState? session) {
  final uid = session == null ? null : meOf(session)?.uid;
  return uid == null || uid.isEmpty
      ? null
      : 'recommendationsHealthMetricsOptIn_$uid';
}

Future<Map<String, Object?>?> _healthMetricsForRecommendations(
  bool optedIn,
  HealthSyncService service,
) => optedIn ? service.recommendationMetrics() : Future.value(null);

Future<void> refreshSuggestions(BuildContext context, WidgetRef ref) async {
  try {
    final query = ref.read(recommendationsQueryProvider);
    final session = ref.read(sessionProvider).asData?.value;
    final key = _healthRecommendationOptInKey(session);
    final optedIn = key != null && ref.read(prefsProvider).getBool(key) == true;
    final healthMetrics = await _healthMetricsForRecommendations(
      optedIn,
      ref.read(healthSyncProvider),
    );
    final data = await ref
        .read(reposProvider)
        .recommendations(
          force: true,
          query: query,
          healthMetrics: healthMetrics,
        );
    ref.invalidate(recommendationsProvider);
    final categories = query.trim().isEmpty
        ? recommendationCategories
        : const ['youtube', 'spotify', 'books', 'activities'];
    final hasItems = categories.any(
      (category) =>
          ((data[category] as Map?)?['items'] as List?)?.isNotEmpty ?? false,
    );
    if (!hasItems && context.mounted) {
      showSnack(context, context.tr('recommendations_no_matches'));
    }
  } on RateLimitedFailure {
    if (context.mounted) showSnack(context, context.tr('check_back_tomorrow'));
  } on AppFailure {
    if (context.mounted) showSnack(context, context.tr('generic_error'));
  }
}

String _categoryTitle(BuildContext context, String category) =>
    context.tr('rec_$category');

String _healthMetricSummary(BuildContext context, Object? rawMetrics) {
  if (rawMetrics is! Map) return '';
  final metrics = Map<String, dynamic>.from(rawMetrics);
  final parts = <String>[];
  final steps = metrics['avgSteps'];
  if (steps is num) {
    parts.add(
      context.tr('rec_metric_steps', {'value': steps.round().toString()}),
    );
  }
  final activeCalories = metrics['avgActiveCalories'];
  if (activeCalories is num) {
    parts.add(
      context.tr('rec_metric_active_calories', {
        'value': activeCalories.round().toString(),
      }),
    );
  }
  final totalCalories = metrics['avgTotalCalories'];
  if (totalCalories is num) {
    parts.add(
      context.tr('rec_metric_total_calories', {
        'value': totalCalories.round().toString(),
      }),
    );
  }
  final distance = metrics['avgDistanceMeters'];
  if (distance is num) {
    parts.add(
      context.tr('rec_metric_distance', {'value': distance.round().toString()}),
    );
  }
  final workoutMinutes = metrics['avgWorkoutMinutes'];
  if (workoutMinutes is num) {
    parts.add(
      context.tr('rec_metric_workout', {
        'value': workoutMinutes.round().toString(),
      }),
    );
  }
  final sleepMinutes = metrics['avgSleepMinutes'];
  if (sleepMinutes is num) {
    parts.add(
      context.tr('rec_metric_sleep', {
        'value': (sleepMinutes / 60).toStringAsFixed(1),
      }),
    );
  }
  return parts.isEmpty
      ? ''
      : context.tr('rec_health_metric_context', {'metrics': parts.join(' · ')});
}

IconData _categoryIcon(String category) => switch (category) {
  'youtube' => LucideIcons.video,
  'spotify' => LucideIcons.music2,
  'books' => LucideIcons.bookOpen,
  'activities' => LucideIcons.sparkles,
  _ => LucideIcons.sparkles,
};

Future<void> _openRecommendation(
  BuildContext context,
  String category,
  Map<String, dynamic> item,
) async {
  if (category == 'activities') {
    context.push('/s/me/recommendations/activity', extra: item);
    return;
  }
  final url = item['url']?.toString();
  if (url != null && url.isNotEmpty) await openLink(url);
}

class RecommendationCard extends StatelessWidget {
  const RecommendationCard({
    super.key,
    required this.category,
    required this.item,
  });

  final String category;
  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final title = (item['title'] ?? '').toString();
    final description = (item['description'] ?? '').toString();
    final image = (item['thumbnailUrl'] ?? item['imageUrl'])?.toString();
    final wellnessFocus = item['wellnessFocus']?.toString();
    final healthMetricSummary = _healthMetricSummary(
      context,
      item['healthMetrics'],
    );
    final subtitle = switch (category) {
      'youtube' => context.tr('rec_youtube_source'),
      'spotify' => ((item['artists'] as List?) ?? const []).join(', '),
      'books' => ((item['authors'] as List?) ?? const []).join(', '),
      'activities' => context.tr('rec_minutes', {
        'n': (item['durationMinutes'] ?? '').toString(),
      }),
      _ => '',
    };

    return SoftCard(
      padding: const EdgeInsets.all(14),
      onTap: () => _openRecommendation(context, category, item),
      child: Row(
        children: [
          if (image != null && image.startsWith('https://'))
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.network(
                image,
                width: 72,
                height: 72,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    IconHolder(_categoryIcon(category)),
              ),
            )
          else
            IconHolder(_categoryIcon(category)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.labelLarge),
                if (category == 'activities' &&
                    (wellnessFocus == 'mental' ||
                        wellnessFocus == 'physical')) ...[
                  const SizedBox(height: 3),
                  Text(
                    context.tr('rec_wellness_$wellnessFocus'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                if (healthMetricSummary.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    healthMetricSummary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(LucideIcons.arrowUpRight, size: 18),
        ],
      ),
    );
  }
}

class PersonalizationSummary extends StatelessWidget {
  const PersonalizationSummary({super.key, required this.value});

  final Map<String, dynamic> value;

  @override
  Widget build(BuildContext context) {
    final preferences = value['preferences'] is Map
        ? Map<String, dynamic>.from(value['preferences'] as Map)
        : <String, dynamic>{};
    final goals = (value['goals'] as List? ?? const [])
        .map((goal) => context.tr('goal_${goal.toString()}'))
        .toList();
    final interests = (preferences['contentTypes'] as List? ?? const [])
        .map((type) => context.tr('rec_interest_${type.toString()}'))
        .toList();
    final languages = (preferences['languages'] as List? ?? const [])
        .map((language) => context.tr('rec_language_${language.toString()}'))
        .toList();
    final mood = value['mood'] is Map
        ? Map<String, dynamic>.from(value['mood'] as Map)
        : null;
    final moodTags = (mood?['tags'] as List? ?? const []).join(', ');
    final healthMetricSummary = _healthMetricSummary(
      context,
      value['healthMetrics'],
    );

    return SoftCard(
      tint: Tint.lavender,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr('rec_personalized'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            context.tr('rec_personalization_intro'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Text(
            context.tr('rec_privacy_note'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (goals.isNotEmpty ||
              interests.isNotEmpty ||
              languages.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final item in [...goals, ...interests, ...languages])
                  Chip(visualDensity: VisualDensity.compact, label: Text(item)),
              ],
            ),
          ],
          const SizedBox(height: 8),
          if (mood == null)
            Text(
              context.tr('rec_no_recent_checkin'),
              style: Theme.of(context).textTheme.bodySmall,
            )
          else
            Text(
              context.tr('rec_recent_checkin', {
                'date': (mood['date'] ?? '').toString(),
                'mood': (mood['mood'] ?? '—').toString(),
                'energy': (mood['energy'] ?? '—').toString(),
                'stress': (mood['stress'] ?? '—').toString(),
                'tags': moodTags.isEmpty ? '—' : moodTags,
              }),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (healthMetricSummary.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              healthMetricSummary,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

Widget _categorySection(
  BuildContext context,
  String category,
  Map<String, dynamic> data,
) {
  final value = data[category] is Map
      ? Map<String, dynamic>.from(data[category] as Map)
      : <String, dynamic>{'status': 'empty', 'items': const []};
  final items = (value['items'] as List? ?? const [])
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SectionTitle(_categoryTitle(context, category)),
      if (items.isNotEmpty)
        for (final item in items) ...[
          RecommendationCard(category: category, item: item),
          const SizedBox(height: 10),
        ]
      else
        SoftCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(_categoryIcon(category), size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      value['status'] == 'not_configured' ||
                              value['status'] == 'configuration_error'
                          ? context.tr('rec_setup_needed')
                          : value['status'] == 'unavailable' ||
                                value['status'] == 'quota_limited'
                          ? context.tr('rec_provider_unavailable')
                          : context.tr('rec_category_empty'),
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    if ((value['message'] ?? '').toString().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        value['message'].toString(),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

class RecommendationsScreen extends ConsumerStatefulWidget {
  const RecommendationsScreen({super.key});

  @override
  ConsumerState<RecommendationsScreen> createState() =>
      _RecommendationsScreenState();
}

class _RecommendationsScreenState extends ConsumerState<RecommendationsScreen> {
  final _search = TextEditingController();
  final SpeechToText _speech = SpeechToText();
  bool _speechAvailable = false;
  bool _listening = false;
  bool _voiceSearching = false;
  bool _healthOptInSaving = false;
  bool _useHealthMetrics = false;
  String _speechBase = '';

  @override
  void initState() {
    super.initState();
    final session = ref.read(sessionProvider).asData?.value;
    final key = _healthRecommendationOptInKey(session);
    _useHealthMetrics = key == null
        ? false
        : ref.read(prefsProvider).getBool(key) ?? false;
    _initSpeech();
  }

  Future<void> _setHealthMetricsOptIn(bool enabled) async {
    setState(() => _healthOptInSaving = true);
    try {
      final session = ref.read(sessionProvider).asData?.value;
      final key = _healthRecommendationOptInKey(session);
      if (key == null) throw StateError('Student account is unavailable');
      final saved = await ref.read(prefsProvider).setBool(key, enabled);
      if (!saved) throw StateError('Could not save Health Connect preference');
      if (!mounted) return;
      setState(() => _useHealthMetrics = enabled);
      ref.invalidate(recommendationsProvider);
    } catch (error, stackTrace) {
      developer.log(
        'Could not save Health Connect recommendation preference.',
        error: error,
        stackTrace: stackTrace,
        name: 'RecommendationsScreen',
      );
      if (mounted) showSnack(context, context.tr('generic_error'));
    } finally {
      if (mounted) setState(() => _healthOptInSaving = false);
    }
  }

  Future<void> _initSpeech() async {
    try {
      final ok = await _speech.initialize(
        onStatus: (status) {
          if (!mounted) return;
          if (status == 'notListening' || status == 'done') {
            setState(() => _listening = false);
          }
        },
        onError: (_) {
          if (!mounted) return;
          setState(() => _listening = false);
        },
      );
      if (mounted) setState(() => _speechAvailable = ok);
    } catch (_) {
      if (mounted) setState(() => _speechAvailable = false);
    }
  }

  @override
  void dispose() {
    _speech.stop();
    _search.dispose();
    super.dispose();
  }

  void _submit(String value) {
    ref.read(recommendationsQueryProvider.notifier).set(value.trim());
  }

  Future<void> _toggleListening() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    if (!_speechAvailable) {
      final ok = await _speech.initialize(
        onStatus: (status) {
          if (!mounted) return;
          if (status == 'notListening' || status == 'done')
            setState(() => _listening = false);
        },
        onError: (_) {
          if (!mounted) return;
          setState(() => _listening = false);
        },
      );
      if (!mounted) return;
      setState(() => _speechAvailable = ok);
      if (!ok) {
        showSnack(
          context,
          'Speech recognition unavailable. Check microphone permission.',
        );
        return;
      }
    }
    _speechBase = _search.text.trim();
    setState(() => _listening = true);
    await _speech.listen(
      onResult: (result) {
        if (!mounted) return;
        final text = _speechBase.isEmpty
            ? result.recognizedWords
            : '$_speechBase ${result.recognizedWords}'.trim();
        _search.value = _search.value.copyWith(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
          composing: TextRange.empty,
        );
        if (result.finalResult) setState(() => _listening = false);
      },
      listenOptions: SpeechListenOptions(
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _voiceSearch() async {
    final text = _search.text.trim();
    if (text.isEmpty) return;
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
    }
    setState(() => _voiceSearching = true);
    try {
      final session = ref.read(sessionProvider).asData?.value;
      final key = _healthRecommendationOptInKey(session);
      final optedIn =
          key != null && ref.read(prefsProvider).getBool(key) == true;
      final healthMetrics = await _healthMetricsForRecommendations(
        optedIn,
        ref.read(healthSyncProvider),
      );
      final data = await ref
          .read(reposProvider)
          .voiceSearchRecommendations(text, healthMetrics: healthMetrics);
      final topic = (data['extractedTopic'] ?? text).toString();
      _search.text = topic;
      _search.selection = TextSelection.collapsed(offset: topic.length);
      ref.read(recommendationsQueryProvider.notifier).set(topic);
      // Update the provider cache by invalidating so it refetches? We got data directly.
      // Easiest: set query and invalidate; but that would refetch. Instead, override via a temp provider is complex.
      // Simpler: set query, then invalidate - it'll fetch by topic (cached by backend/query). Acceptable.
      // Better: directly set state by using a manual approach. We'll just invalidate and let it use the query.
      ref.invalidate(recommendationsProvider);
      if (mounted) showSnack(context, 'Searching for: $topic');
    } on AppFailure catch (e) {
      if (mounted) showSnack(context, failureMessage(context, e));
    } catch (_) {
      if (mounted) showSnack(context, context.tr('generic_error'));
    } finally {
      if (mounted) setState(() => _voiceSearching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recommendations = ref.watch(recommendationsProvider);
    final query = ref.watch(recommendationsQueryProvider);
    final searching = query.trim().isNotEmpty;
    return AppScaffold(
      title: context.tr('recommendations'),
      showBack: true,
      padBottomForNav: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          TextField(
            controller: _search,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _voiceSearch(),
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: _listening
                  ? 'Listening...'
                  : context.tr('rec_search_hint'),
              prefixIcon: const Icon(LucideIcons.search),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (searching || _search.text.trim().isNotEmpty)
                    IconButton(
                      icon: const Icon(LucideIcons.x),
                      tooltip: 'Clear',
                      onPressed: () {
                        _search.clear();
                        _submit('');
                        setState(() {});
                      },
                    ),
                  IconButton(
                    icon: Icon(
                      _listening ? LucideIcons.micOff : LucideIcons.mic,
                    ),
                    tooltip: _listening ? 'Stop listening' : 'Speak',
                    color: _listening ? Colors.red : null,
                    onPressed: _voiceSearching ? null : _toggleListening,
                  ),
                  IconButton(
                    icon: _voiceSearching
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(LucideIcons.send),
                    tooltip: 'Search',
                    onPressed: _voiceSearching ? null : _voiceSearch,
                  ),
                ],
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          SoftCard(
            tint: Tint.lavender,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _useHealthMetrics,
              onChanged: _healthOptInSaving ? null : _setHealthMetricsOptIn,
              title: Text(context.tr('rec_use_health_metrics')),
              subtitle: Text(context.tr('rec_use_health_metrics_detail')),
            ),
          ),
          const SizedBox(height: 12),
          SecondaryButton(
            label: context.tr('refresh_suggestions'),
            icon: LucideIcons.refreshCw,
            onPressed: () => refreshSuggestions(context, ref),
          ),
          const SizedBox(height: 16),
          recommendations.when(
            loading: () => const LinearProgressIndicator(),
            error: (error, _) => ErrorState(
              onRetry: () => ref.invalidate(recommendationsProvider),
            ),
            data: (data) {
              final categories = searching
                  ? const ['youtube', 'spotify', 'books', 'activities']
                  : orderedRecommendationCategories(data);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!searching)
                    PersonalizationSummary(
                      value: data['personalization'] is Map
                          ? Map<String, dynamic>.from(
                              data['personalization'] as Map,
                            )
                          : const {},
                    ),
                  if (searching)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        context.tr('rec_search_results', {'q': query}),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  for (final category in categories)
                    _categorySection(context, category, data),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class ActivityRecommendationScreen extends StatelessWidget {
  const ActivityRecommendationScreen({super.key, required this.suggestion});

  final Map<String, dynamic> suggestion;

  @override
  Widget build(BuildContext context) {
    final steps = (suggestion['steps'] as List? ?? const [])
        .map((step) => step.toString())
        .toList();
    final game = suggestion['appGame']?.toString();
    final wellnessFocus = suggestion['wellnessFocus']?.toString();
    final healthMetricSummary = _healthMetricSummary(
      context,
      suggestion['healthMetrics'],
    );
    final gameKey = switch (game) {
      'steady_breath' => 'game_steady_breath',
      'calm_balance' => 'game_calm_balance',
      'focus_garden' => 'game_focus_garden',
      _ => null,
    };

    return AppScaffold(
      title: context.tr('rec_activity_detail'),
      showBack: true,
      padBottomForNav: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          SoftCard(
            tint: Tint.sage,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (suggestion['title'] ?? '').toString(),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (wellnessFocus == 'mental' ||
                    wellnessFocus == 'physical') ...[
                  const SizedBox(height: 4),
                  Text(context.tr('rec_wellness_$wellnessFocus')),
                ],
                const SizedBox(height: 8),
                Text((suggestion['description'] ?? '').toString()),
                if (healthMetricSummary.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(healthMetricSummary),
                ],
                const SizedBox(height: 8),
                Text(
                  context.tr('rec_minutes', {
                    'n': (suggestion['durationMinutes'] ?? '').toString(),
                  }),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ],
            ),
          ),
          SectionTitle(context.tr('rec_activity_steps')),
          for (var index = 0; index < steps.length; index++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(radius: 14, child: Text('${index + 1}')),
                  const SizedBox(width: 12),
                  Expanded(child: Text(steps[index])),
                ],
              ),
            ),
          const SizedBox(height: 16),
          PrimaryButton(
            label: gameKey == null
                ? context.tr('done')
                : context.tr('rec_start_game', {'game': context.tr(gameKey)}),
            onPressed: () {
              if (gameKey == null) {
                context.pop();
              } else {
                context.push('/s/play/$game');
              }
            },
          ),
        ],
      ),
    );
  }
}

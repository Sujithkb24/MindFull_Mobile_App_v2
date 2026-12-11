import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/auth/session_controller.dart';
import '../../core/auth/session_state.dart';
import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/ui/components.dart';
import '../../core/ui/tokens.dart';
import '../activity/health_sync_service.dart';
import '../mind/mood_screens.dart';
import '../recommendations/recommendations_screen.dart';

final _homeStatsProvider = FutureProvider.autoDispose<Map<String, dynamic>>((
  ref,
) async {
  final repos = ref.read(reposProvider);
  final out = <String, dynamic>{};
  try {
    out['games'] = await repos.gameStats();
  } catch (_) {}
  try {
    out['summary'] = await repos.activitySummary();
  } catch (_) {}
  return out;
});

Widget _homeRecommendations(
  BuildContext context,
  WidgetRef ref,
  Map<String, dynamic> data,
) {
  final cards = <Widget>[];
  for (final category in orderedRecommendationCategories(data)) {
    final provider = data[category];
    final items = provider is Map ? provider['items'] as List? : null;
    final first = items != null && items.isNotEmpty && items.first is Map
        ? items.first as Map
        : null;
    if (first != null) {
      cards
        ..add(
          RecommendationCard(
            category: category,
            item: Map<String, dynamic>.from(first),
          ),
        )
        ..add(const SizedBox(height: 10));
    }
  }
  if (cards.isEmpty) {
    return Column(
      children: [
        Text(
          context.tr('rec_no_items_yet'),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        SecondaryButton(
          label: context.tr('refresh_suggestions'),
          icon: LucideIcons.refreshCw,
          onPressed: () => refreshSuggestions(context, ref),
        ),
        TextButton(
          onPressed: () => context.push('/s/me/recommendations'),
          child: Text(context.tr('recommendations')),
        ),
      ],
    );
  }
  return Column(
    children: [
      ...cards,
      TextButton(
        onPressed: () => context.push('/s/me/recommendations'),
        child: Text(context.tr('recommendations')),
      ),
    ],
  );
}

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = meOf(sessionValue(ref));
    final name =
        (me?.alias?.isNotEmpty ?? false) && (me?.displayName.isEmpty ?? true)
        ? me!.alias!
        : (me?.displayName ?? '');
    final recs = ref.watch(recommendationsProvider);
    final stats = ref.watch(_homeStatsProvider);
    final health = ref.watch(healthStateProvider);

    return AppScaffold(
      title: context.tr('greeting', {'name': name}),
      padBottomForNav: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          // The main action is visible at once: today's check-in with tappable faces.
          SoftCard(
            tint: Tint.lavender,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('checkin_prompt'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var i = 1; i <= 5; i++)
                      Semantics(
                        button: true,
                        label: context.tr('mood_$i'),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(32),
                          onTap: () => showMoodSheet(context, initialMood: i),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                MoodFace(level: i, size: 44),
                                const SizedBox(height: 4),
                                SizedBox(
                                  width: 52,
                                  child: Text(
                                    context.tr('mood_$i'),
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Stats row
          Row(
            children: [
              Expanded(
                child: SoftCard(
                  padding: const EdgeInsets.all(16),
                  tint: Tint.peach,
                  child: Column(
                    children: [
                      const Icon(LucideIcons.flame),
                      const SizedBox(height: 4),
                      Text(
                        '${(stats.asData?.value['games'] as Map?)?['streak'] ?? 0}',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        context.tr('play'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SoftCard(
                  padding: const EdgeInsets.all(16),
                  tint: Tint.sage,
                  onTap: () => context.push('/s/me/activity'),
                  child: Column(
                    children: [
                      const Icon(LucideIcons.footprints),
                      const SizedBox(height: 4),
                      Text(
                        health.asData?.value.today?.steps.toString() ?? '—',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        context.tr('steps_today'),
                        style: Theme.of(context).textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SectionTitle(context.tr('recommendations')),
          recs.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => ErrorState(
              onRetry: () => ref.invalidate(recommendationsProvider),
            ),
            data: (data) => _homeRecommendations(context, ref, data),
          ),
          const SizedBox(height: 16),
          InkWell(
            borderRadius: BorderRadius.circular(32),
            onTap: () => context.push('/help'),
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Tint.support.color(isDark(context)),
                borderRadius: BorderRadius.circular(32),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    LucideIcons.lifeBuoy,
                    color: Tint.support.onColor(isDark(context)),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    context.tr('need_help_now'),
                    style: Theme.of(context).textTheme.labelLarge!.copyWith(
                      color: Tint.support.onColor(isDark(context)),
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
}

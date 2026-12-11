import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/ui/components.dart';
import '../../core/ui/tokens.dart';

final _statsProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  try {
    return await ref.read(reposProvider).gameStats();
  } catch (_) {
    return {};
  }
});

final _achievementsProvider = FutureProvider.autoDispose<List<dynamic>>((ref) async {
  try {
    return await ref.read(reposProvider).achievements();
  } catch (_) {
    return [];
  }
});

class PlayHubScreen extends ConsumerWidget {
  const PlayHubScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(_statsProvider).asData?.value ?? const {};
    final ach = ref.watch(_achievementsProvider).asData?.value ?? const [];
    final games = [
      ('calm_balance', 'game_calm_balance', LucideIcons.circleDot, Tint.sky),
      ('steady_breath', 'game_steady_breath', LucideIcons.wind, Tint.lavender),
      ('focus_garden', 'game_focus_garden', LucideIcons.sprout, Tint.sage),
    ];
    return AppScaffold(
      title: context.tr('play'),
      padBottomForNav: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 8),
        Row(children: [
          for (final e in [('streak', LucideIcons.flame), ('points', LucideIcons.star), ('level', LucideIcons.award)]) ...[
            Expanded(
              child: SoftCard(
                padding: const EdgeInsets.all(16),
                tint: Tint.peach,
                child: Column(children: [
                  Icon(e.$2),
                  const SizedBox(height: 4),
                  Text('${stats[e.$1] ?? 0}', style: Theme.of(context).textTheme.titleLarge),
                  Text(e.$1, style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
            ),
            if (e.$1 != 'level') const SizedBox(width: 8),
          ],
        ]),
        const SizedBox(height: 24),
        for (final g in games) ...[
          SoftCard(
            tint: g.$4,
            onTap: () => context.push('/s/play/${g.$1}'),
            child: Row(children: [
              IconHolder(g.$3, tint: g.$4),
              const SizedBox(width: 16),
              Expanded(child: Text(context.tr(g.$2), style: Theme.of(context).textTheme.titleLarge)),
              const Icon(LucideIcons.chevronRight),
            ]),
          ),
          const SizedBox(height: 12),
        ],
        if (ach.isNotEmpty) ...[
          SectionTitle('★'),
          Wrap(spacing: 12, runSpacing: 12, children: [
            for (final a in ach.whereType<Map>())
              Opacity(
                opacity: a['unlocked'] == true ? 1 : 0.4, // locked achievements are dimmed
                child: Container(
                  width: 96,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Tint.butter.color(isDark(context)), borderRadius: BorderRadius.circular(Tokens.rCard)),
                  child: Column(children: [
                    Icon(a['unlocked'] == true ? LucideIcons.trophy : LucideIcons.lock),
                    const SizedBox(height: 4),
                    Text((a['title'] ?? a['name'] ?? '').toString(), textAlign: TextAlign.center, maxLines: 2, style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
              ),
          ]),
        ],
      ]),
    );
  }
}

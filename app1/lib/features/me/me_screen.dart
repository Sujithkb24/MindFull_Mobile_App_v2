import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/auth/session_controller.dart';
import '../../core/auth/session_state.dart';
import '../../core/l10n/strings.dart';
import '../../core/ui/components.dart';
import '../../core/ui/tokens.dart';

class MeScreen extends ConsumerWidget {
  const MeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = meOf(sessionValue(ref));
    final rows = [
      (LucideIcons.sparkles, 'recommendations', '/s/me/recommendations', Tint.lavender),
      (LucideIcons.footprints, 'activity', '/s/me/activity', Tint.sage),
      (LucideIcons.heartHandshake, 'counselling', '/s/me/counselling', Tint.sky),
      (LucideIcons.bell, 'notifications', '/s/me/notifications', Tint.butter),
      (LucideIcons.settings, 'settings', '/s/me/settings', Tint.peach),
    ];
    return AppScaffold(
      title: context.tr('tab_me'),
      padBottomForNav: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 8),
        SoftCard(
          tint: Tint.lavender,
          child: Row(children: [
            const IconHolder(LucideIcons.user),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(me?.displayName ?? '', style: Theme.of(context).textTheme.titleLarge),
                if (me?.alias != null) Text(me!.alias!, style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        for (final r in rows) ...[
          SoftCard(
            tint: r.$4,
            onTap: () => context.push(r.$3),
            child: Row(children: [
              IconHolder(r.$1, tint: r.$4),
              const SizedBox(width: 16),
              Expanded(child: Text(context.tr(r.$2), style: Theme.of(context).textTheme.titleLarge)),
              const Icon(LucideIcons.chevronRight),
            ]),
          ),
          const SizedBox(height: 12),
        ],
      ]),
    );
  }
}

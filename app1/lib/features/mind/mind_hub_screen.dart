import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/strings.dart';
import '../../core/ui/components.dart';
import '../../core/ui/tokens.dart';
import 'mood_screens.dart';

class MindHubScreen extends StatelessWidget {
  const MindHubScreen({super.key});
  @override
  Widget build(BuildContext context) => AppScaffold(
        title: context.tr('tab_mind'),
        padBottomForNav: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 8),
          SoftCard(
            tint: Tint.lavender,
            onTap: () => showMoodSheet(context),
            child: Row(children: [
              const IconHolder(LucideIcons.smile),
              const SizedBox(width: 16),
              Expanded(child: Text(context.tr('checkin_prompt'), style: Theme.of(context).textTheme.titleLarge)),
            ]),
          ),
          const SizedBox(height: 16),
          SoftCard(
            onTap: () => context.push('/s/mind/assessments'),
            child: Row(children: [
              const IconHolder(LucideIcons.clipboardList),
              const SizedBox(width: 16),
              Expanded(child: Text(context.tr('assessments'), style: Theme.of(context).textTheme.titleLarge)),
              const Icon(LucideIcons.chevronRight),
            ]),
          ),
          const SizedBox(height: 16),
          SoftCard(
            tint: Tint.sage,
            onTap: () => context.push('/s/me/activity'),
            child: Row(children: [
              const IconHolder(LucideIcons.moon, tint: Tint.sage),
              const SizedBox(width: 16),
              Expanded(child: Text(context.tr('activity'), style: Theme.of(context).textTheme.titleLarge)),
              const Icon(LucideIcons.chevronRight),
            ]),
          ),
          const SizedBox(height: 32),
          const MoodHistory(),
        ]),
      );
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../auth/session_controller.dart';
import '../auth/session_state.dart';
import '../l10n/strings.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'helplines.dart';

/// Server-sent support prompt (assessments and chat). `helplines` from the server
/// replace the bundled list when present.
class SupportPrompt {
  const SupportPrompt({
    required this.show,
    this.severity,
    this.message,
    this.helplines = const [],
    this.offerCounsellingRequest = false,
  });
  final bool show;
  final String? severity, message;
  final List<Helpline> helplines;
  final bool offerCounsellingRequest;

  static SupportPrompt? fromJson(dynamic j) {
    if (j is! Map) return null;
    return SupportPrompt(
      show: j['show'] == true,
      severity: j['severity']?.toString(),
      message: j['message']?.toString(),
      helplines: (j['helplines'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Helpline.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      offerCounsellingRequest: j['offerCounsellingRequest'] == true,
    );
  }
}

/// Full-screen supportive sheet. Cannot be dismissed by accident.
Future<void> showSupportSheet(BuildContext context, SupportPrompt p) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      useSafeArea: true,
      builder: (_) => SupportSheet(prompt: p),
    );

class SupportSheet extends ConsumerWidget {
  const SupportSheet({super.key, required this.prompt});
  final SupportPrompt prompt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(supportConfigProvider).asData?.value;
    final lines = prompt.helplines.isNotEmpty ? prompt.helplines : (cfg?.helplines ?? const []);
    final dark = isDark(context);
    return PopScope(
      canPop: false,
      child: Container(
        color: Tint.support.color(dark),
        height: double.infinity,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(LucideIcons.heartHandshake, size: 40, color: Tint.support.onColor(dark)),
            const SizedBox(height: 16),
            Text(context.tr('support_sheet_title'),
                style: Theme.of(context).textTheme.displayMedium!.copyWith(color: Tint.support.onColor(dark))),
            const SizedBox(height: 12),
            if (prompt.message != null)
              Text(prompt.message!, style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: Tint.support.onColor(dark))),
            const SizedBox(height: 24),
            for (final h in lines) HelplineTile(name: h.name, number: h.number, hours: h.hours),
            const SizedBox(height: 12),
            if (prompt.offerCounsellingRequest || ref.read(sessionProvider).asData?.value is StudentActive) ...[
              PrimaryButton(
                label: context.tr('request_counsellor_now'),
                onPressed: () {
                  Navigator.of(context).pop();
                  context.push('/s/me/counselling/request?urgent=1');
                },
              ),
              const SizedBox(height: 12),
            ],
            SecondaryButton(label: context.tr('support_continue'), onPressed: () => Navigator.of(context).pop()),
          ]),
        ),
      ),
    );
  }
}

/// Always reachable, works offline and in every session state (even signed out).
class HelpScreen extends ConsumerWidget {
  const HelpScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(supportConfigProvider).asData?.value;
    final signedIn = sessionValue(ref) is StudentActive;
    return AppScaffold(
      title: context.tr('get_help'),
      showBack: true,
      showHelp: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.tr('urgent_note'), style: Theme.of(context).textTheme.bodyLarge),
        const SizedBox(height: 24),
        if (cfg != null) ...[
          HelplineTile(name: cfg.campusName, number: cfg.campusPhone),
          for (final h in cfg.helplines) HelplineTile(name: h.name, number: h.number, hours: h.hours),
        ],
        const SizedBox(height: 12),
        if (signedIn) ...[
          PrimaryButton(
              label: context.tr('request_counsellor_now'),
              onPressed: () => context.push('/s/me/counselling/request?urgent=1')),
          const SizedBox(height: 12),
        ],
        SecondaryButton(
            label: context.tr('game_steady_breath'),
            icon: LucideIcons.wind,
            onPressed: () => context.push('/help/breathe')),
        SoftCard(
          tint: Tint.sage,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.tr('grounding_title'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(context.tr('grounding_body'), style: Theme.of(context).textTheme.bodyLarge),
          ]),
        ),
      ]),
    );
  }
}

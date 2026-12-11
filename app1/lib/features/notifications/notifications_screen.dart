import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/ui/components.dart';
import '../../core/ui/failure_message.dart';
import '../../core/ui/tokens.dart';

class _Inbox {
  _Inbox(this.items, this.next);
  final List<Map<String, dynamic>> items;
  final String? next;
}

final _inboxProvider = FutureProvider.autoDispose<_Inbox>((ref) async {
  final r = await ref.read(reposProvider).notifications();
  return _Inbox(r.list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList(), r.nextCursor);
});

/// Notification inbox (students and parents). Refreshes on open and on resume.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key, this.parent = false});
  final bool parent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inbox = ref.watch(_inboxProvider);
    return AppScaffold(
      title: context.tr('notifications'),
      showBack: !parent,
      padBottomForNav: parent,
      actions: [
        TextButton(
          onPressed: () async {
            await ref.read(reposProvider).markAllRead();
            ref.invalidate(_inboxProvider);
          },
          child: Text(context.tr('done')),
        ),
      ],
      child: inbox.when(
        loading: () => const Padding(padding: EdgeInsets.only(top: 32), child: LinearProgressIndicator()),
        error: (e, _) => ErrorState(message: failureMessage(context, e), onRetry: () => ref.invalidate(_inboxProvider)),
        data: (d) => d.items.isEmpty
            ? EmptyState(message: context.tr('no_notifications'), icon: LucideIcons.bell)
            : Column(children: [
                const SizedBox(height: 8),
                for (final n in d.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SoftCard(
                      padding: const EdgeInsets.all(16),
                      tint: n['read'] == true || n['readAt'] != null ? null : Tint.lavender,
                      onTap: () async {
                        final id = n['id']?.toString();
                        if (id != null) ref.read(reposProvider).markRead(id);
                        final route = routeForNotification(n['type']?.toString(), n, isParent: parent);
                        if (route != null && context.mounted) context.push(route);
                        ref.invalidate(_inboxProvider);
                      },
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text((n['title'] ?? '').toString(), style: Theme.of(context).textTheme.labelLarge),
                        if ((n['body'] ?? '').toString().isNotEmpty) Text(n['body'].toString(), style: Theme.of(context).textTheme.bodySmall),
                      ]),
                    ),
                  ),
              ]),
      ),
    );
  }
}

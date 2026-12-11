import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/auth/session_controller.dart';
import '../../core/auth/session_state.dart';
import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/providers.dart';
import '../../core/support/helplines.dart';
import '../../core/ui/components.dart';
import '../../core/ui/failure_message.dart';
import '../../core/ui/tokens.dart';
import '../activity/health_sync_service.dart';
import 'scope_keys.dart';

// ======================= Main settings =======================
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _pickLang(WidgetRef ref, String code) async {
    await ref.read(localeProvider.notifier).set(Locale(code));
    try {
      await ref.read(reposProvider).updateUser({'locale': code});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final mode = ref.watch(themeModeProvider);
    final lang = ref.watch(localeProvider).languageCode;
    final me = meOf(sessionValue(ref));
    final health = ref.watch(healthStateProvider).asData?.value;
    return AppScaffold(
      title: context.tr('settings'),
      showBack: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 8),
        Text(context.tr('language'), style: t.titleLarge),
        const SizedBox(height: 8),
        ChoiceChips(
          options: const {'en': 'English', 'hi': 'हिंदी', 'kn': 'ಕನ್ನಡ'},
          selected: {lang},
          onToggle: (c) => _pickLang(ref, c),
        ),
        const SectionTitleGap(),
        Text(context.tr('appearance'), style: t.titleLarge),
        const SizedBox(height: 8),
        ChoiceChips(
          options: {
            'light': context.tr('theme_light'),
            'dark': context.tr('theme_dark'),
            'system': context.tr('theme_system'),
          },
          selected: {mode.name},
          onToggle: (m) => ref.read(themeModeProvider.notifier).set(ThemeMode.values.byName(m)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(context.tr('reduce_motion')),
          value: ref.watch(reduceMotionProvider),
          onChanged: (v) => ref.read(reduceMotionProvider.notifier).set(v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(context.tr('hide_in_recents')),
          value: ref.watch(hideInRecentsProvider),
          onChanged: (v) => ref.read(hideInRecentsProvider.notifier).set(v),
        ),
        const SectionTitleGap(),
        _Tile(icon: LucideIcons.share2, label: context.tr('sharing'), onTap: () => context.push('/s/me/settings/sharing')),
        _Tile(icon: LucideIcons.users, label: context.tr('guardians'), onTap: () => context.push('/s/me/settings/guardians')),
        _Tile(
          icon: LucideIcons.footprints,
          label: '${context.tr('activity')}${health?.connected == true ? ' ✓' : ''}',
          onTap: () => context.push('/s/me/activity'),
        ),
        _Tile(icon: LucideIcons.refreshCw, label: context.tr('sync_problems'), onTap: () => context.push('/s/me/settings/sync')),
        const SectionTitleGap(),
        Text(context.tr('my_data'), style: t.titleLarge),
        const SizedBox(height: 8),
        SecondaryButton(
          label: context.tr('export_data'),
          onPressed: () async {
            try {
              await ref.read(reposProvider).exportData();
              if (context.mounted) showSnack(context, context.tr('request_sent'));
            } catch (e) {
              if (context.mounted) showSnack(context, failureMessage(context, e));
            }
          },
        ),
        const SizedBox(height: 12),
        SecondaryButton(label: context.tr('delete_account'), onPressed: () => _confirmDelete(context, ref)),
        const SectionTitleGap(),
        Text(context.tr('about'), style: t.titleLarge),
        const SizedBox(height: 8),
        Text('${ref.watch(appVersionProvider)}', style: t.bodySmall),
        Text(context.tr('fonts_licence'), style: t.bodySmall),
        if (me != null) Text(me.alias ?? '', style: t.bodySmall),
        const SizedBox(height: 16),
        SecondaryButton(label: context.tr('log_out'), onPressed: () => ref.read(sessionProvider.notifier).signOut()),
      ]),
    );
  }
}

class SectionTitleGap extends StatelessWidget {
  const SectionTitleGap({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox(height: 32);
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: SoftCard(
          padding: const EdgeInsets.all(16),
          onTap: onTap,
          child: Row(children: [
            Icon(icon),
            const SizedBox(width: 16),
            Expanded(child: Text(label, style: Theme.of(context).textTheme.labelLarge)),
            const Icon(LucideIcons.chevronRight),
          ]),
        ),
      );
}

/// Delete account: explains the 7 day grace period, asks to sign in again and type DELETE.
Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
  final c = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(context.tr('delete_confirm')),
        const SizedBox(height: 12),
        TextField(controller: c),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.tr('cancel'))),
        TextButton(onPressed: () => Navigator.pop(context, c.text.trim() == 'DELETE'), child: Text(context.tr('confirm'))),
      ],
    ),
  );
  if (ok != true) return;
  try {
    // Recent sign-in is required; ask the server, and sign in again if it is refused.
    await ref.read(reposProvider).deleteAccount();
    await ref.read(sessionProvider.notifier).signOut();
  } catch (e) {
    if (context.mounted) showSnack(context, failureMessage(context, e));
  }
}

// ======================= Sharing =======================
final _consentProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) => ref.read(reposProvider).consents());
final _summaryProvider = FutureProvider.autoDispose<List<dynamic>>((ref) async {
  try {
    return await ref.read(reposProvider).sharingSummary();
  } catch (_) {
    return [];
  }
});

class SharingScreen extends ConsumerStatefulWidget {
  const SharingScreen({super.key});
  @override
  ConsumerState<SharingScreen> createState() => _SharingScreenState();
}

class _SharingScreenState extends ConsumerState<SharingScreen> {
  final Map<String, bool> _local = {};

  bool _on(Map<String, dynamic> c, String k) {
    if (_local.containsKey(k)) return _local[k]!;
    final s = c['scopes'] ?? c['counsellor'] ?? c;
    return s is Map && s[k] == true;
  }

  /// Optimistic update; rolls back with a message when the call fails.
  Future<void> _toggle(String k, bool v, {bool parent = false}) async {
    final before = _local[k];
    setState(() => _local[k] = v);
    try {
      final repos = ref.read(reposProvider);
      if (parent) {
        await repos.saveParentConsent({k: v});
      } else {
        await repos.saveConsents({'scopes': {k: v}});
      }
      ref.invalidate(_summaryProvider);
    } catch (e) {
      if (!mounted) return;
      setState(() => before == null ? _local.remove(k) : _local[k] = before);
      showSnack(context, failureMessage(context, e));
    }
  }

  Future<void> _confirm(String key, Future<void> Function() action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        content: Text(context.tr(key)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.tr('cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(context.tr('confirm'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await action();
      ref.invalidate(_summaryProvider);
    } catch (e) {
      if (mounted) showSnack(context, failureMessage(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final consents = ref.watch(_consentProvider);
    final summary = ref.watch(_summaryProvider).asData?.value ?? const [];
    final me = meOf(sessionValue(ref));
    final adult = me?.isAdult ?? false;
    return AppScaffold(
      title: context.tr('sharing'),
      showBack: true,
      child: consents.when(
        loading: () => const Padding(padding: EdgeInsets.only(top: 32), child: LinearProgressIndicator()),
        error: (e, _) => ErrorState(message: failureMessage(context, e), onRetry: () => ref.invalidate(_consentProvider)),
        data: (c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 8),
          Text(context.tr('sharing_counsellor'), style: t.titleLarge),
          const SizedBox(height: 8),
          for (final k in counsellorScopes)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(context.tr('scope_$k')),
              subtitle: Text(context.tr('scope_${k}_eg')),
              value: _on(c, k),
              // Answer-level sharing only makes sense with screening results shared.
              onChanged: (v) => _toggle(k, v),
            ),
          const SectionTitleGap(),
          Text(context.tr('sharing_parent'), style: t.titleLarge),
          const SizedBox(height: 8),
          if (adult)
            for (final k in parentScopes)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.tr('scope_$k')),
                subtitle: Text(context.tr('scope_${k}_eg')),
                value: _on(c, k),
                onChanged: (v) => _toggle(k, v, parent: true),
              )
          else
            SoftCard(tint: Tint.lavender, child: Text(context.tr('privacy_minor_guardian'), style: t.bodyLarge)),
          const SectionTitleGap(),
          Text(context.tr('who_sees'), style: t.titleLarge),
          const SizedBox(height: 8),
          if (summary.isEmpty)
            Text(context.tr('nothing_shared'), style: t.bodyLarge)
          else
            for (final s in summary.whereType<Map>())
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.eye),
                title: Text((s['counsellorAlias'] ?? s['alias'] ?? '').toString()),
                subtitle: Text('${(s['categories'] ?? s['shared'] ?? const []).join(', ')}${s['identityRevealed'] == true ? ' · ${context.tr('revealed')}' : ''}'),
              ),
          const SizedBox(height: 16),
          SoftCard(tint: Tint.support, child: Text(context.tr('safety_note'), style: t.bodyLarge!.copyWith(color: Tint.support.onColor(isDark(context))))),
          const SizedBox(height: 16),
          SecondaryButton(
            label: context.tr('reveal_name'),
            onPressed: () => _confirm('reveal_confirm', () async {
              final cid = (summary.whereType<Map>().firstOrNull?['counsellorId'])?.toString();
              if (cid != null) await ref.read(reposProvider).revealIdentity(cid);
            }),
          ),
          const SizedBox(height: 12),
          SecondaryButton(label: context.tr('end_link'), onPressed: () => _confirm('end_link_confirm', () => ref.read(reposProvider).endCounsellorLink())),
        ]),
      ),
    );
  }
}

// ======================= Guardians (student) =======================
final _guardiansProvider = FutureProvider.autoDispose<List<dynamic>>((ref) => ref.read(reposProvider).guardians());

class StudentGuardiansScreen extends ConsumerWidget {
  const StudentGuardiansScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(_guardiansProvider);
    final adult = meOf(sessionValue(ref))?.isAdult ?? false;
    return AppScaffold(
      title: context.tr('guardians'),
      showBack: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 8),
        if (!adult) SoftCard(tint: Tint.lavender, child: Text(context.tr('guardians_minor'), style: Theme.of(context).textTheme.bodyLarge)),
        const SizedBox(height: 12),
        list.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => ErrorState(onRetry: () => ref.invalidate(_guardiansProvider)),
          data: (l) => Column(children: [
            for (final g in l.whereType<Map>())
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text((g['relation'] ?? '').toString()),
                subtitle: Text((g['status'] ?? '').toString()),
                trailing: adult
                    ? IconButton(
                        tooltip: context.tr('cancel'),
                        icon: const Icon(LucideIcons.userMinus),
                        onPressed: () async {
                          await ref.read(reposProvider).revokeGuardian((g['id'] ?? g['guardianId']).toString());
                          ref.invalidate(_guardiansProvider);
                        },
                      )
                    : null,
              ),
          ]),
        ),
      ]),
    );
  }
}

// ======================= Sync problems =======================
class SyncProblemsScreen extends ConsumerStatefulWidget {
  const SyncProblemsScreen({super.key});
  @override
  ConsumerState<SyncProblemsScreen> createState() => _SyncProblemsScreenState();
}

class _SyncProblemsScreenState extends ConsumerState<SyncProblemsScreen> {
  late Future<List<Map<String, Object?>>> _f = ref.read(outboxProvider).failed();
  void _reload() => setState(() => _f = ref.read(outboxProvider).failed());

  @override
  Widget build(BuildContext context) => AppScaffold(
        title: context.tr('sync_problems'),
        showBack: true,
        child: FutureBuilder(
          future: _f,
          builder: (_, s) {
            final items = s.data ?? const [];
            if (items.isEmpty) return EmptyState(message: context.tr('sync_nothing'), icon: LucideIcons.check);
            return Column(children: [
              for (final i in items)
                ListTile(
                  title: Text('${i['kind']} · ${i['path']}'),
                  subtitle: Text((i['last_error'] ?? '').toString()),
                  trailing: Wrap(children: [
                    TextButton(onPressed: () async { await ref.read(outboxProvider).retry(i['id'] as int); _reload(); }, child: Text(context.tr('retry'))),
                    TextButton(onPressed: () async { await ref.read(outboxProvider).discard(i['id'] as int); _reload(); }, child: Text(context.tr('discard'))),
                  ]),
                ),
            ]);
          },
        ),
      );
}

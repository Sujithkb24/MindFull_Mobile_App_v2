import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/network/failures.dart';
import '../../core/providers.dart';
import '../../core/support/helplines.dart';
import '../../core/ui/components.dart';
import '../../core/ui/failure_message.dart';
import '../../core/ui/tokens.dart';

class _CounsellingData {
  _CounsellingData(this.requests, this.appointments, this.counsellor);
  final List<Map<String, dynamic>> requests, appointments;
  final Map<String, dynamic>? counsellor;

  Map<String, dynamic>? get openRequest => requests
      .where((r) => const {'pending', 'declined', 'accepted', 'scheduled'}.contains(r['status']))
      .firstOrNull;
}

List<Map<String, dynamic>> _maps(List<dynamic> l) =>
    l.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

final counsellingProvider = FutureProvider.autoDispose<_CounsellingData>((ref) async {
  final repos = ref.read(reposProvider);
  final reqs = _maps(await repos.counsellingRequests());
  List<Map<String, dynamic>> appts = [];
  try {
    appts = _maps(await repos.appointments());
  } catch (_) {}
  Map<String, dynamic>? c;
  try {
    c = await repos.myCounsellor();
  } catch (_) {}
  return _CounsellingData(reqs, appts, c);
});

DateTime? _dt(dynamic v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

/// Join button shows from 10 minutes before the start until 30 minutes after the end.
bool canJoin(Map<String, dynamic> a, [DateTime? now]) {
  final n = now ?? DateTime.now();
  final s = _dt(a['startAt'] ?? a['startsAt']);
  final e = _dt(a['endAt'] ?? a['endsAt']) ?? s?.add(const Duration(minutes: 50));
  if (s == null || e == null) return false;
  return !n.isBefore(s.subtract(const Duration(minutes: 10))) && !n.isAfter(e.add(const Duration(minutes: 30)));
}

class CounsellingScreen extends ConsumerWidget {
  const CounsellingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(counsellingProvider);
    return AppScaffold(
      title: context.tr('counselling'),
      showBack: true,
      child: RefreshIndicatorShim(
        onRefresh: () async => ref.invalidate(counsellingProvider),
        child: data.when(
          loading: () => const Padding(padding: EdgeInsets.only(top: 32), child: LinearProgressIndicator()),
          error: (e, _) => ErrorState(message: failureMessage(context, e), onRetry: () => ref.invalidate(counsellingProvider)),
          data: (d) => _body(context, ref, d),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, _CounsellingData d) {
    final t = Theme.of(context).textTheme;
    final open = d.openRequest;
    final upcoming = d.appointments.where((a) => const {'scheduled', 'confirmed'}.contains(a['status'])).toList();
    final past = d.appointments.where((a) => a['status'] == 'completed').toList();
    final lastClosed = d.requests.where((r) => const {'cancelled', 'expired'}.contains(r['status'])).firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 16),
      if (open == null && upcoming.isEmpty) ...[
        SoftCard(
          tint: Tint.lavender,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(lastClosed != null ? context.tr('counselling_closed') : context.tr('counselling_intro'), style: t.bodyLarge),
            const SizedBox(height: 16),
            PrimaryButton(label: context.tr('talk_counsellor'), onPressed: () => context.push('/s/me/counselling/request')),
          ]),
        ),
      ],
      if (open != null && const {'pending', 'declined'}.contains(open['status'])) // a decline is never shown as a decline
        SoftCard(
          tint: Tint.butter,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.tr('finding_counsellor'), style: t.titleLarge),
            const SizedBox(height: 12),
            SecondaryButton(
              label: context.tr('cancel_request'),
              onPressed: () async {
                try {
                  await ref.read(reposProvider).cancelCounsellingRequest(open['id'].toString());
                  ref.invalidate(counsellingProvider);
                } catch (e) {
                  if (context.mounted) showSnack(context, failureMessage(context, e));
                }
              },
            ),
          ]),
        ),
      if (d.counsellor != null) ...[
        const SizedBox(height: 16),
        _CounsellorCard(c: d.counsellor!),
      ],
      for (final a in upcoming) ...[
        const SizedBox(height: 16),
        _AppointmentCard(a: a, onChanged: () => ref.invalidate(counsellingProvider)),
      ],
      if (past.isNotEmpty) ...[
        SectionTitle(context.tr('counselling')),
        for (final a in past)
          ListTile(
            leading: const Icon(LucideIcons.check),
            title: Text(_fmt(_dt(a['startAt'] ?? a['startsAt']))),
            subtitle: Text((a['mode'] ?? '').toString()),
          ),
      ],
      const SizedBox(height: 24),
      Text(context.tr('alias_note'), style: t.bodySmall),
    ]);
  }

  String _fmt(DateTime? d) => d == null ? '—' : DateFormat('EEE d MMM, h:mm a').format(d);
}

class _CounsellorCard extends StatelessWidget {
  const _CounsellorCard({required this.c});
  final Map<String, dynamic> c;
  @override
  Widget build(BuildContext context) {
    final langs = (c['languages'] as List? ?? const []).join(', ');
    final spec = (c['specialisations'] as List? ?? const []).join(', ');
    return SoftCard(
      tint: Tint.sky,
      child: Row(children: [
        const IconHolder(LucideIcons.heartHandshake, tint: Tint.sky),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text((c['displayName'] ?? c['name'] ?? '').toString(), style: Theme.of(context).textTheme.labelLarge),
            if ((c['title'] ?? '').toString().isNotEmpty) Text(c['title'].toString(), style: Theme.of(context).textTheme.bodySmall),
            if (langs.isNotEmpty) Text(langs, style: Theme.of(context).textTheme.bodySmall),
            if (spec.isNotEmpty) Text(spec, style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      ]),
    );
  }
}

class _AppointmentCard extends ConsumerWidget {
  const _AppointmentCard({required this.a, required this.onChanged});
  final Map<String, dynamic> a;
  final VoidCallback onChanged;

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(context.tr('reason')),
        content: TextField(controller: reason, maxLength: 200),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.tr('cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(context.tr('confirm'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(reposProvider).cancelAppointment(a['id'].toString(), reason.text.trim());
      onChanged();
    } on ForbiddenFailure {
      if (context.mounted) showSnack(context, context.tr('cancel_too_late')); // blocked within 1 hour of the start
    } catch (e) {
      if (context.mounted) showSnack(context, failureMessage(context, e));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final start = _dt(a['startAt'] ?? a['startsAt']);
    final t = Theme.of(context).textTheme;
    return SoftCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.tr('next_session'), style: t.bodySmall),
        Text(start == null ? '—' : DateFormat('EEE d MMM, h:mm a').format(start), style: t.titleLarge),
        Text((a['mode'] ?? 'video').toString(), style: t.bodySmall),
        const SizedBox(height: 16),
        if (canJoin(a) && a['roomId'] != null)
          PrimaryButton(label: context.tr('join_session'), icon: LucideIcons.video, onPressed: () => context.push('/s/call/${a['roomId']}')),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          TextButton(onPressed: () => _cancel(context, ref), child: Text(context.tr('cancel'))),
          TextButton(
            onPressed: () async {
              try {
                await ref.read(reposProvider).rescheduleRequest(a['id'].toString());
                if (context.mounted) showSnack(context, context.tr('request_sent'));
              } catch (e) {
                if (context.mounted) showSnack(context, failureMessage(context, e));
              }
            },
            child: Text(context.tr('ask_other_time')),
          ),
          TextButton(
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (_) => AlertDialog(
                  content: Text(context.tr('ask_other_counsellor')),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.tr('cancel'))),
                    TextButton(onPressed: () => Navigator.pop(context, true), child: Text(context.tr('confirm'))),
                  ],
                ),
              );
              if (ok != true) return;
              try {
                await ref.read(reposProvider).counsellorChange();
                if (context.mounted) showSnack(context, context.tr('request_sent'));
              } catch (e) {
                if (context.mounted) showSnack(context, failureMessage(context, e));
              }
            },
            child: Text(context.tr('ask_other_counsellor')),
          ),
        ]),
      ]),
    );
  }
}

/// Pull-to-refresh wrapper that works inside a SingleChildScrollView body.
class RefreshIndicatorShim extends StatelessWidget {
  const RefreshIndicatorShim({super.key, required this.onRefresh, required this.child});
  final Future<void> Function() onRefresh;
  final Widget child;
  @override
  Widget build(BuildContext context) => Column(children: [
        Align(
          alignment: Alignment.centerRight,
          child: IconButton(tooltip: context.tr('retry'), icon: const Icon(LucideIcons.refreshCw, size: 18), onPressed: onRefresh),
        ),
        child,
      ]);
}

// ---------------- Request form ----------------
class CounsellingRequestScreen extends ConsumerStatefulWidget {
  const CounsellingRequestScreen({super.key, this.urgent = false});
  final bool urgent;
  @override
  ConsumerState<CounsellingRequestScreen> createState() => _CounsellingRequestScreenState();
}

class _CounsellingRequestScreenState extends ConsumerState<CounsellingRequestScreen> {
  static const _reasons = ['academic_stress', 'sleep', 'anxiety', 'relationships', 'other'];
  String _reason = 'academic_stress';
  late String _urgency = widget.urgent ? 'urgent' : 'routine';
  String _mode = 'video';
  String _lang = 'en';
  final _note = TextEditingController();
  final _key = const Uuid().v4(); // one key per form, reused on retry
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    setState(() { _busy = true; _error = null; });
    try {
      await ref.read(reposProvider).createCounsellingRequest({
        'reason': _reason,
        'urgency': _urgency,
        'preferredMode': _mode,
        'preferredLanguage': _lang,
        if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
      }, idempotencyKey: _key);
      if (mounted) context.pop();
    } on ConflictFailure {
      if (mounted) context.pop(); // an open request already exists: show it instead
    } catch (e) {
      if (mounted) setState(() => _error = failureMessage(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cfg = ref.watch(supportConfigProvider).asData?.value;
    final online = ref.watch(connectivityProvider).asData?.value ?? true;
    return AppScaffold(
      title: context.tr('talk_counsellor'),
      showBack: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 16),
        Text(context.tr('reason'), style: t.labelLarge),
        const SizedBox(height: 8),
        ChoiceChips(
          options: {for (final r in _reasons) r: context.tr('reason_$r')},
          selected: {_reason},
          onToggle: (v) => setState(() => _reason = v),
        ),
        const SizedBox(height: 16),
        Text(context.tr('urgency'), style: t.labelLarge),
        const SizedBox(height: 8),
        ChoiceChips(
          options: {
            'routine': context.tr('urgency_routine'),
            'soon': context.tr('urgency_soon'),
            'urgent': context.tr('urgency_urgent'),
          },
          selected: {_urgency},
          onToggle: (v) => setState(() => _urgency = v),
        ),
        if (_urgency == 'urgent') ...[
          const SizedBox(height: 16),
          Text(context.tr('urgent_note'), style: t.bodyLarge),
          const SizedBox(height: 12),
          if (cfg != null) for (final h in cfg.helplines) HelplineTile(name: h.name, number: h.number, hours: h.hours),
        ],
        const SizedBox(height: 16),
        ChoiceChips(
          options: {'video': 'Video', 'chat': 'Chat', 'in_person': 'In person'},
          selected: {_mode},
          onToggle: (v) => setState(() => _mode = v),
        ),
        const SizedBox(height: 16),
        ChoiceChips(
          options: const {'en': 'English', 'hi': 'हिंदी', 'kn': 'ಕನ್ನಡ'},
          selected: {_lang},
          onToggle: (v) => setState(() => _lang = v),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _note,
          maxLength: 500,
          maxLines: 4,
          decoration: InputDecoration(hintText: context.tr('request_note_hint')),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: t.bodyLarge)),
        const SizedBox(height: 16),
        if (!online) Text(context.tr('offline'), style: t.bodySmall),
        PrimaryButton(label: context.tr('submit'), loading: _busy, onPressed: online ? _submit : null),
      ]),
    );
  }
}

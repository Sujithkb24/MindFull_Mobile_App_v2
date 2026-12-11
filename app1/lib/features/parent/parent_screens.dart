import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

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
import '../settings/settings_screens.dart' show SectionTitleGap;

List<Map<String, dynamic>> _maps(List<dynamic> l) => l.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

final _childrenProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>(
    (ref) async => _maps(await ref.read(reposProvider).children()));

String trendText(BuildContext c, String? t) => switch (t) {
      'improving' => c.tr('trend_improving'),
      'needs_support' => c.tr('trend_needs_support'),
      _ => c.tr('trend_steady'),
    };

Tint trendTint(String? t) => switch (t) {
      'improving' => Tint.sage,
      'needs_support' => Tint.butter, // never an alarm colour
      _ => Tint.sky,
    };

// ======================= Home =======================
class ParentHomeScreen extends ConsumerWidget {
  const ParentHomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kids = ref.watch(_childrenProvider);
    return AppScaffold(
      title: context.tr('parent_children'),
      padBottomForNav: true,
      showHelp: false,
      child: kids.when(
        loading: () => const Padding(padding: EdgeInsets.only(top: 32), child: LinearProgressIndicator()),
        error: (e, _) => ErrorState(message: failureMessage(context, e), onRetry: () => ref.invalidate(_childrenProvider)),
        data: (list) => Column(children: [
          const SizedBox(height: 8),
          if (list.isEmpty) EmptyState(message: context.tr('not_shared'), icon: LucideIcons.users),
          for (final k in list) ...[
            _ChildCard(k: k),
            const SizedBox(height: 12),
          ],
        ]),
      ),
    );
  }
}

class _ChildCard extends StatelessWidget {
  const _ChildCard({required this.k});
  final Map<String, dynamic> k;
  @override
  Widget build(BuildContext context) {
    final id = (k['studentId'] ?? k['id']).toString();
    final waiting = (k['status'] ?? k['accountStatus']) == 'pending_guardian_consent' || (k['consentStatus'] ?? '') == 'pending';
    final adult = k['isAdult'] == true;
    final trend = (k['trend'] ?? k['latestTrend'])?.toString();
    final t = Theme.of(context).textTheme;
    return SoftCard(
      tint: waiting ? Tint.butter : trendTint(trend),
      onTap: () => context.push('/p/child/$id'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const IconHolder(LucideIcons.user),
          const SizedBox(width: 16),
          Expanded(child: Text((k['displayName'] ?? k['firstName'] ?? '').toString(), style: t.titleLarge)),
        ]),
        const SizedBox(height: 12),
        if (waiting) ...[
          Text(context.tr('consent_waiting'), style: t.bodyLarge),
          const SizedBox(height: 12),
          PrimaryButton(label: context.tr('give_consent'), onPressed: () => context.push('/p/child/$id/consent')),
        ] else ...[
          Text(trendText(context, trend), style: t.bodyLarge),
          if (adult) Padding(padding: const EdgeInsets.only(top: 8), child: Text(context.tr('child_adult_note'), style: t.bodySmall)),
        ],
      ]),
    );
  }
}

// ======================= Weekly progress =======================
class ChildProgressScreen extends ConsumerStatefulWidget {
  const ChildProgressScreen({super.key, required this.studentId});
  final String studentId;
  @override
  ConsumerState<ChildProgressScreen> createState() => _ChildProgressScreenState();
}

class _ChildProgressScreenState extends ConsumerState<ChildProgressScreen> {
  late Future<({Map<String, dynamic> data, DateTime? cachedAt})> _f = ref.read(reposProvider).progress(widget.studentId);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return AppScaffold(
      title: context.tr('weekly_summary'),
      showBack: true,
      showHelp: false,
      child: FutureBuilder(
        future: _f,
        builder: (_, s) {
          if (s.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.only(top: 32), child: LinearProgressIndicator());
          if (s.hasError) {
            return ErrorState(message: failureMessage(context, s.error!), onRetry: () => setState(() => _f = ref.read(reposProvider).progress(widget.studentId)));
          }
          final d = s.data!.data;
          if (d['shared'] == false || d['status'] == 'not_shared') {
            return Padding(padding: const EdgeInsets.only(top: 32), child: Text(context.tr('not_shared'), style: t.bodyLarge));
          }
          final trend = d['trend']?.toString();
          final updated = DateTime.tryParse((d['updatedAt'] ?? d['lastUpdated'] ?? '').toString())?.toLocal() ?? s.data!.cachedAt;
          Widget stat(IconData i, String label, Object? v) => Expanded(
                child: SoftCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(children: [
                    Icon(i),
                    const SizedBox(height: 4),
                    Text('${v ?? 0}', style: t.titleLarge),
                    Text(label, style: t.bodySmall, textAlign: TextAlign.center),
                  ]),
                ),
              );
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 8),
            SoftCard(
              tint: trendTint(trend),
              child: Text(trendText(context, trend), style: t.titleLarge),
            ),
            const SizedBox(height: 12),
            Text(context.tr('days_active', {'n': '${d['daysActive'] ?? 0}'}), style: t.bodyLarge),
            const SizedBox(height: 12),
            Row(children: [
              stat(LucideIcons.smile, context.tr('checkins'), d['moodCheckIns'] ?? d['checkIns']),
              const SizedBox(width: 8),
              stat(LucideIcons.wind, context.tr('breathing_sessions'), d['breathingSessions']),
              const SizedBox(width: 8),
              stat(LucideIcons.clipboardCheck, context.tr('questionnaires_done'), d['questionnaires']),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              stat(LucideIcons.footprints, context.tr('step_goal_days'), d['stepGoalDays']),
              const SizedBox(width: 8),
              stat(LucideIcons.moon, context.tr('sleep_goal_days'), d['sleepGoalDays']),
            ]),
            const SizedBox(height: 16),
            if (d['counselling'] is Map)
              SoftCard(
                tint: Tint.sky,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if ((d['counselling'] as Map)['connected'] == true) Text(context.tr('connected_counsellor'), style: t.labelLarge),
                  if ((d['counselling'] as Map)['nextSession'] != null)
                    Text('${context.tr('next_session')}: ${_fmtDate((d['counselling'] as Map)['nextSession'])}', style: t.bodySmall),
                ]),
              ),
            const SizedBox(height: 16),
            SoftCard(
              tint: Tint.lavender,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.tr('cannot_see'), style: t.labelLarge),
                const SizedBox(height: 4),
                Text(context.tr('cannot_see_body'), style: t.bodyLarge),
              ]),
            ),
            const SizedBox(height: 12),
            Text(context.tr('weekly_updated'), style: t.bodySmall),
            if (updated != null) Text(context.tr('last_updated', {'date': DateFormat('d MMM, h:mm a').format(updated)}), style: t.bodySmall),
            const SizedBox(height: 16),
            SecondaryButton(label: context.tr('history_12w'), onPressed: () => context.push('/p/child/${widget.studentId}/history')),
            const SizedBox(height: 12),
            SecondaryButton(label: context.tr('consent_intro_short'), onPressed: () => context.push('/p/child/${widget.studentId}/consent')),
          ]);
        },
      ),
    );
  }

  String _fmtDate(dynamic v) {
    final d = DateTime.tryParse(v.toString())?.toLocal();
    return d == null ? '' : DateFormat('EEE d MMM, h:mm a').format(d);
  }
}

class ChildHistoryScreen extends ConsumerWidget {
  const ChildHistoryScreen({super.key, required this.studentId});
  final String studentId;
  @override
  Widget build(BuildContext context, WidgetRef ref) => AppScaffold(
        title: context.tr('history_12w'),
        showBack: true,
        showHelp: false,
        child: FutureBuilder(
          future: ref.read(reposProvider).progressHistory(studentId),
          builder: (_, s) {
            if (s.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.only(top: 32), child: LinearProgressIndicator());
            if (s.hasError) return ErrorState(message: failureMessage(context, s.error!), onRetry: () {});
            final weeks = _maps(s.data!);
            return Column(children: [
              const SizedBox(height: 16),
              SizedBox(
                height: 200,
                child: BarChart(BarChartData(
                  maxY: 7,
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  titlesData: const FlTitlesData(show: false),
                  barGroups: [
                    for (var i = 0; i < weeks.length; i++)
                      BarChartGroupData(x: i, barRods: [
                        BarChartRodData(toY: ((weeks[i]['daysActive'] ?? 0) as num).toDouble(), width: 14, borderRadius: BorderRadius.circular(6), color: accent(context)),
                      ]),
                  ],
                )),
              ),
              const SizedBox(height: 12),
              // trend dots
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final w in weeks)
                  Tooltip(
                    message: trendText(context, w['trend']?.toString()),
                    child: Container(width: 14, height: 14, decoration: BoxDecoration(shape: BoxShape.circle, color: trendTint(w['trend']?.toString()).color(isDark(context)), border: Border.all(color: accent(context).withValues(alpha: 0.4)))),
                  ),
              ]),
            ]);
          },
        ),
      );
}

// ======================= Guardian consent =======================
const _purposes = ['screening', 'mood', 'activity', 'chatbot', 'counselling'];

class ChildConsentScreen extends ConsumerStatefulWidget {
  const ChildConsentScreen({super.key, required this.studentId});
  final String studentId;
  @override
  ConsumerState<ChildConsentScreen> createState() => _ChildConsentScreenState();
}

class _ChildConsentScreenState extends ConsumerState<ChildConsentScreen> {
  // Nothing is pre-switched on: every purpose starts off and visible.
  final Map<String, bool> _p = {for (final k in _purposes) k: false};
  bool _busy = false;
  String? _error;

  Future<void> _grant() async {
    setState(() { _busy = true; _error = null; });
    try {
      await ref.read(reposProvider).guardianConsent(widget.studentId, {'purposes': _p});
      ref.invalidate(_childrenProvider);
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) setState(() => _error = failureMessage(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _withdraw() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        content: Text(context.tr('consent_withdraw_body')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.tr('cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(context.tr('confirm'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(reposProvider).withdrawGuardianConsent(widget.studentId);
      ref.invalidate(_childrenProvider);
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) showSnack(context, failureMessage(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return AppScaffold(
      title: context.tr('give_consent'),
      showBack: true,
      showHelp: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 8),
        Text(context.tr('consent_intro'), style: t.bodyLarge),
        const SizedBox(height: 16),
        for (final k in _purposes)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.tr('consent_${k == 'screening' ? 'screening' : k}')),
            value: _p[k]!,
            onChanged: (v) => setState(() => _p[k] = v),
          ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: t.bodyLarge)),
        const SizedBox(height: 16),
        PrimaryButton(label: context.tr('give_consent'), loading: _busy, onPressed: _p.values.any((v) => v) ? _grant : null),
        const SizedBox(height: 12),
        SecondaryButton(label: context.tr('withdraw_consent'), onPressed: _withdraw),
      ]),
    );
  }
}

// ======================= Crisis notice =======================
class CrisisNoticeScreen extends ConsumerWidget {
  const CrisisNoticeScreen({super.key, required this.studentId});
  final String studentId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final cfg = ref.watch(supportConfigProvider).asData?.value;
    final dark = isDark(context);
    return AppScaffold(
      title: context.tr('crisis_headline'),
      showHelp: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 8),
        // The notice never says why: the server sends no details.
        FutureBuilder(
          future: _childPhone(ref),
          builder: (_, s) => s.data == null || s.data!.isEmpty
              ? const SizedBox()
              : Padding(padding: const EdgeInsets.only(bottom: 12), child: PrimaryButton(label: context.tr('crisis_call_child'), icon: LucideIcons.phone, onPressed: () => callWithFallback(context, s.data!))),
        ),
        if (cfg != null) ...[
          HelplineTile(name: context.tr('crisis_call_campus'), number: cfg.campusPhone, hours: cfg.campusName),
          for (final h in cfg.helplines) HelplineTile(name: h.name, number: h.number, hours: h.hours),
        ],
        SectionTitleGap2(context.tr('tips_title')),
        FutureBuilder(
          future: ref.read(reposProvider).supportInfo(studentId),
          builder: (_, s) {
            final tips = (s.data?['tips'] as List?)?.map((e) => e.toString()).toList() ??
                [context.tr('crisis_tip_1'), context.tr('crisis_tip_2'), context.tr('crisis_tip_3')];
            return Column(children: [
              for (final tip in tips)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SoftCard(tint: Tint.sage, padding: const EdgeInsets.all(16), child: Text(tip, style: t.bodyLarge!.copyWith(color: Tint.sage.onColor(dark)))),
                ),
            ]);
          },
        ),
      ]),
    );
  }

  Future<String?> _childPhone(WidgetRef ref) async {
    try {
      final info = await ref.read(reposProvider).supportInfo(studentId);
      return (info['childPhone'] ?? info['phone'])?.toString();
    } catch (_) {
      return null;
    }
  }
}

class SectionTitleGap2 extends StatelessWidget {
  const SectionTitleGap2(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => SectionTitle(text);
}

// ======================= Support =======================
class ParentSupportScreen extends ConsumerWidget {
  const ParentSupportScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(supportConfigProvider).asData?.value;
    final lang = ref.watch(localeProvider).languageCode;
    return AppScaffold(
      title: context.tr('tab_support'),
      padBottomForNav: true,
      showHelp: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 8),
        if (cfg != null) ...[
          HelplineTile(name: cfg.campusName, number: cfg.campusPhone, hours: context.tr('campus_contact')),
          for (final h in cfg.helplines) HelplineTile(name: h.name, number: h.number, hours: h.hours),
        ],
        SectionTitle(context.tr('tips_title')),
        FutureBuilder(
          future: ref.read(reposProvider).resources(audience: 'parent', lang: lang),
          builder: (_, s) {
            if (s.connectionState != ConnectionState.done) return const LinearProgressIndicator();
            if (s.hasError) return Text(context.tr('offline'), style: Theme.of(context).textTheme.bodySmall);
            return Column(children: [
              for (final r in _maps(s.data!))
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: SoftCard(
                    padding: const EdgeInsets.all(16),
                    onTap: () => openLink((r['url'] ?? r['link'] ?? '').toString()), // opens in the browser
                    child: Row(children: [
                      const IconHolder(LucideIcons.bookOpen),
                      const SizedBox(width: 12),
                      Expanded(child: Text((r['title'] ?? '').toString(), style: Theme.of(context).textTheme.labelLarge)),
                    ]),
                  ),
                ),
            ]);
          },
        ),
      ]),
    );
  }
}

// ======================= Settings =======================
class ParentSettingsScreen extends ConsumerStatefulWidget {
  const ParentSettingsScreen({super.key});
  @override
  ConsumerState<ParentSettingsScreen> createState() => _ParentSettingsScreenState();
}

class _ParentSettingsScreenState extends ConsumerState<ParentSettingsScreen> {
  bool _weekly = true;
  bool _crisisLocked = true;

  Future<void> _lang(String code) async {
    await ref.read(localeProvider.notifier).set(Locale(code));
    try {
      await ref.read(reposProvider).updateParent({'language': code});
    } catch (_) {}
  }

  Future<void> _addEmail() async {
    final e = TextEditingController(), p = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(context.tr('add_email_login')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: e, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: context.tr('email'))),
          const SizedBox(height: 12),
          TextField(controller: p, obscureText: true, decoration: InputDecoration(labelText: context.tr('password'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.tr('cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(context.tr('save'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(authServiceProvider).linkEmail(e.text, p.text);
      if (mounted) showSnack(context, context.tr('save'));
    } catch (_) {
      if (mounted) showSnack(context, context.tr('generic_error'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final me = meOf(sessionValue(ref));
    final lang = ref.watch(localeProvider).languageCode;
    return AppScaffold(
      title: context.tr('tab_settings'),
      padBottomForNav: true,
      showHelp: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 8),
        Text(context.tr('language'), style: t.titleLarge),
        const SizedBox(height: 8),
        ChoiceChips(options: const {'en': 'English', 'hi': 'हिंदी', 'kn': 'ಕನ್ನಡ'}, selected: {lang}, onToggle: _lang),
        const SectionTitleGap(),
        Text(context.tr('notifications'), style: t.titleLarge),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(context.tr('crisis_headline')),
          subtitle: Text(context.tr('crisis_locked')),
          value: true,
          onChanged: _crisisLocked ? null : (_) {}, // locked on for parents of minors
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(context.tr('weekly_summary')),
          value: _weekly,
          onChanged: (v) async {
            setState(() => _weekly = v);
            try {
              await ref.read(reposProvider).saveNotificationSettings({'weeklySummary': v});
            } catch (_) {
              if (mounted) setState(() => _weekly = !v);
            }
          },
        ),
        const SectionTitleGap(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(LucideIcons.phone),
          title: Text(context.tr('verified_phone')),
          subtitle: Text((me?.raw['phone'] ?? me?.raw['phoneNumber'] ?? '').toString()),
        ),
        SecondaryButton(label: context.tr('add_email_login'), onPressed: _addEmail),
        const SizedBox(height: 12),
        SecondaryButton(
          label: context.tr('delete_account'),
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (_) => AlertDialog(
                content: Text(context.tr('parent_delete_warn')),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.tr('cancel'))),
                  TextButton(onPressed: () => Navigator.pop(context, true), child: Text(context.tr('confirm'))),
                ],
              ),
            );
            if (ok != true) return;
            try {
              await ref.read(reposProvider).deleteAccount();
              await ref.read(sessionProvider.notifier).signOut();
            } catch (e) {
              if (mounted) showSnack(context, failureMessage(context, e));
            }
          },
        ),
        const SizedBox(height: 12),
        SecondaryButton(label: context.tr('log_out'), onPressed: () => ref.read(sessionProvider.notifier).signOut()),
      ]),
    );
  }
}

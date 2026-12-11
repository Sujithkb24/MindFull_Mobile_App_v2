import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/session_controller.dart';
import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/ui/components.dart';
import '../../core/ui/failure_message.dart';
import '../../core/ui/tokens.dart';

/// Students under 18 see only this screen (plus Get help) until a guardian agrees.
/// If a guardian later withdraws consent, the account returns here.
class GuardianPendingScreen extends ConsumerStatefulWidget {
  const GuardianPendingScreen({super.key});
  @override
  ConsumerState<GuardianPendingScreen> createState() => _GuardianPendingScreenState();
}

class _GuardianPendingScreenState extends ConsumerState<GuardianPendingScreen> {
  final _contact = TextEditingController();
  String _relation = 'mother';
  bool _busy = false;
  String? _error;
  List<dynamic> _invites = [];
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    // Poll /auth/me every 20 seconds while visible; the router moves on when active.
    _poll = Timer.periodic(const Duration(seconds: 20), (_) => ref.read(sessionProvider.notifier).refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final l = await ref.read(reposProvider).guardians();
      if (mounted) setState(() => _invites = l);
    } catch (_) {}
  }

  Future<void> _invite() async {
    final c = _contact.text.trim();
    if (c.isEmpty) return;
    setState(() { _busy = true; _error = null; });
    try {
      final isEmail = c.contains('@');
      await ref.read(reposProvider).inviteGuardian(
          relation: _relation, email: isEmail ? c : null, phone: isEmail ? null : c);
      _contact.clear();
      await _load();
      if (mounted) showSnack(context, context.tr('request_sent'));
    } catch (e) {
      if (mounted) setState(() => _error = failureMessage(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _statusLabel(String s) => switch (s) {
        'used' || 'accepted' => context.tr('status_used'),
        'expired' => context.tr('status_expired'),
        _ => context.tr('status_sent'),
      };

  @override
  Widget build(BuildContext context) => AppScaffold(
        title: context.tr('guardian_title'),
        actions: [TextButton(onPressed: () => ref.read(sessionProvider.notifier).signOut(), child: Text(context.tr('log_out')))],
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 8),
          Text(context.tr('guardian_why'), style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 24),
          ChoiceChips(
            options: {
              'mother': context.tr('relation_mother'),
              'father': context.tr('relation_father'),
              'guardian': context.tr('relation_guardian'),
              'other': context.tr('relation_other'),
            },
            selected: {_relation},
            onToggle: (v) => setState(() => _relation = v),
          ),
          const SizedBox(height: 16),
          TextField(controller: _contact, decoration: InputDecoration(labelText: context.tr('guardian_contact'))),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: Theme.of(context).textTheme.bodyLarge)),
          const SizedBox(height: 16),
          PrimaryButton(label: context.tr('guardian_invite'), loading: _busy, onPressed: _invite),
          const SizedBox(height: 24),
          for (final i in _invites.whereType<Map>())
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SoftCard(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text((i['relation'] ?? '').toString(), style: Theme.of(context).textTheme.labelLarge),
                      Text(_statusLabel((i['status'] ?? '').toString()), style: Theme.of(context).textTheme.bodySmall),
                    ]),
                  ),
                  if ((i['status'] ?? '') != 'used' && (i['status'] ?? '') != 'accepted')
                    TextButton(
                      onPressed: () async {
                        try {
                          await ref.read(reposProvider).resendGuardianInvite((i['id'] ?? i['inviteId']).toString());
                          _load();
                        } catch (e) {
                          if (context.mounted) showSnack(context, failureMessage(context, e));
                        }
                      },
                      child: Text(context.tr('resend')),
                    ),
                ]),
              ),
            ),
          SoftCard(
            tint: Tint.butter,
            child: Row(children: [
              const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
              const SizedBox(width: 16),
              Expanded(child: Text(context.tr('guardian_waiting'), style: Theme.of(context).textTheme.labelLarge)),
            ]),
          ),
        ]),
      );
}

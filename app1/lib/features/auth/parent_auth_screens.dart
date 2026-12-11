import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pinput/pinput.dart';

import '../../core/auth/session_controller.dart';
import '../../core/config/env.dart';
import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/network/failures.dart';
import '../../core/providers.dart';
import '../../core/ui/components.dart';
import '../../core/ui/failure_message.dart';
import '../../core/ui/tokens.dart';

class ParentOtpArgs {
  const ParentOtpArgs({required this.phone, this.inviteCode});
  final String phone;
  final String? inviteCode; // null for a returning parent
}

/// +91 by default; normalises to the international format.
String normalisePhone(String input) {
  var d = input.replaceAll(RegExp(r'[^0-9+]'), '');
  if (d.startsWith('+')) return d;
  if (d.startsWith('00')) return '+${d.substring(2)}';
  if (d.startsWith('0')) d = d.substring(1);
  return '+91$d';
}

class ParentStartScreen extends ConsumerStatefulWidget {
  const ParentStartScreen({super.key});
  @override
  ConsumerState<ParentStartScreen> createState() => _ParentStartScreenState();
}

class _ParentStartScreenState extends ConsumerState<ParentStartScreen> {
  final _code = TextEditingController(), _phone = TextEditingController();
  bool _returning = false, _busy = false;
  String? _error;

  Future<void> _send() async {
    final phone = normalisePhone(_phone.text);
    final invite = _returning ? null : _code.text.trim(); // held in memory only
    if (phone.length < 10 ||
        (!_returning && (invite == null || invite.isEmpty)))
      return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(reposProvider).startParentOtp(phone, inviteCode: invite);
      if (mounted)
        context.push(
          '/auth/parent-verify',
          extra: ParentOtpArgs(phone: phone, inviteCode: invite),
        );
    } catch (e) {
      if (mounted) setState(() => _error = failureMessage(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppScaffold(
    title: context.tr('welcome_parent'),
    showBack: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const MindProgressBar(value: 0.33),
        const SizedBox(height: 24),
        if (!_returning) ...[
          TextField(
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              labelText: context.tr('parent_invite_code'),
            ),
          ),
          const SizedBox(height: 16),
        ],
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(
            labelText: context.tr('parent_phone'),
            prefixText: '+91 ',
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_error!, style: Theme.of(context).textTheme.bodyLarge),
          ),
        const SizedBox(height: 24),
        PrimaryButton(
          label: context.tr('parent_send_code'),
          loading: _busy,
          onPressed: _send,
        ),
        TextButton(
          onPressed: () => setState(() => _returning = !_returning),
          child: Text(context.tr('returning_parent')),
        ),
        if (Env.isDev)
          Text(
            context.tr('dev_otp_hint'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    ),
  );
}

class ParentVerifyScreen extends ConsumerStatefulWidget {
  const ParentVerifyScreen({super.key, this.args});
  final ParentOtpArgs? args;
  @override
  ConsumerState<ParentVerifyScreen> createState() => _ParentVerifyScreenState();
}

class _ParentVerifyScreenState extends ConsumerState<ParentVerifyScreen> {
  final _pin = TextEditingController();
  Timer? _timer;
  int _wait = 30;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    _wait = 30;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_wait <= 1) t.cancel();
      if (mounted) setState(() => _wait = (_wait - 1).clamp(0, 30));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _verify(String code) async {
    final a = widget.args;
    if (a == null || code.length != 6) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final token = await ref
          .read(reposProvider)
          .verifyParentOtp(a.phone, code, inviteCode: a.inviteCode);
      await ref
          .read(authServiceProvider)
          .signInWithCustomToken(token); // no Firebase Phone Auth
      if (!mounted) return;
      if (a.inviteCode != null) {
        context.go('/auth/parent-register', extra: a.inviteCode);
      } else {
        await ref
            .read(sessionProvider.notifier)
            .refresh(); // returning parent goes home
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error =
              e is AppFailure && failureCode(e) == null && e is! NetworkFailure
              ? context.tr('invalid_code')
              : failureMessage(context, e),
        );
        _pin.clear();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    final a = widget.args;
    if (a == null) return;
    try {
      await ref
          .read(reposProvider)
          .startParentOtp(a.phone, inviteCode: a.inviteCode);
      _startTimer();
    } catch (e) {
      if (mounted) setState(() => _error = failureMessage(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = PinTheme(
      width: 48,
      height: 56,
      textStyle: Theme.of(context).textTheme.titleLarge,
      decoration: BoxDecoration(
        color: cardColor(context),
        borderRadius: BorderRadius.circular(Tokens.rInput),
        border: Border.all(color: ink(context).withValues(alpha: 0.15)),
      ),
    );
    return AppScaffold(
      title: context.tr('parent_enter_code'),
      showBack: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 16),
          const MindProgressBar(value: 0.66),
          const SizedBox(height: 24),
          Text(
            widget.args?.phone ?? '',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 16),
          Center(
            child: Pinput(
              length: 6,
              controller: _pin,
              autofocus: true,
              defaultPinTheme: theme,
              focusedPinTheme: theme.copyWith(
                decoration: theme.decoration!.copyWith(
                  border: Border.all(color: accent(context), width: 2),
                ),
              ),
              onCompleted: _verify,
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                _error!,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
          const SizedBox(height: 24),
          PrimaryButton(
            label: context.tr('parent_verify'),
            loading: _busy,
            onPressed: () => _verify(_pin.text),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: _wait == 0 ? _resend : null,
            child: Text(
              _wait == 0
                  ? context.tr('resend')
                  : '${context.tr('resend')} (${_wait}s)',
            ),
          ),
        ],
      ),
    );
  }
}

class ParentRegisterScreen extends ConsumerStatefulWidget {
  const ParentRegisterScreen({super.key, this.inviteCode});
  final String? inviteCode;
  @override
  ConsumerState<ParentRegisterScreen> createState() =>
      _ParentRegisterScreenState();
}

class _ParentRegisterScreenState extends ConsumerState<ParentRegisterScreen> {
  String _relation = 'guardian';
  bool _busy = false;
  String? _error;

  Future<void> _register() async {
    final code = widget.inviteCode;
    if (code == null) {
      context.go('/auth/parent-start');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(reposProvider)
          .registerParent(
            inviteCode: code,
            relation: _relation,
            language: ref.read(localeProvider).languageCode,
          );
      await ref.read(authServiceProvider).refreshToken();
      await ref.read(sessionProvider.notifier).refresh(); // routes to /p/home
    } catch (e) {
      if (mounted) setState(() => _error = failureMessage(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppScaffold(
    title: context.tr('parent_register_title'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const MindProgressBar(value: 0.9),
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
        const SizedBox(height: 24),
        Text(
          context.tr('language'),
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        ChoiceChips(
          options: const {'en': 'English', 'hi': 'हिंदी', 'kn': 'ಕನ್ನಡ'},
          selected: {ref.watch(localeProvider).languageCode},
          onToggle: (v) => ref.read(localeProvider.notifier).set(Locale(v)),
        ),
        const SizedBox(height: 24),
        SoftCard(
          tint: Tint.sage,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr('parent_welcome_sees'),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              const SizedBox(height: 8),
              Text(
                context.tr('parent_welcome_not_see'),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(_error!, style: Theme.of(context).textTheme.bodyLarge),
          ),
        const SizedBox(height: 24),
        PrimaryButton(
          label: context.tr('continue'),
          loading: _busy,
          onPressed: _register,
        ),
      ],
    ),
  );
}

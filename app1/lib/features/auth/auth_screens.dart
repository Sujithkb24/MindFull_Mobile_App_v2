import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoDatePicker, CupertinoDatePickerMode;
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_controller.dart';
import '../../core/auth/session_state.dart';
import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/network/failures.dart';
import '../../core/providers.dart';
import '../../core/ui/components.dart';
import '../../core/ui/failure_message.dart';
import '../../core/ui/tokens.dart';

class _AuthTheme extends StatelessWidget {
  const _AuthTheme({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        scaffoldBackgroundColor: const Color(0xFFF9F7FF),
        textTheme: theme.textTheme.apply(
          fontFamily: 'Roboto',
          fontFamilyFallback: const ['Arial', 'sans-serif'],
        ),
      ),
      child: child,
    );
  }
}

class _AuthFormPage extends StatelessWidget {
  const _AuthFormPage({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF0EEFF),
    body: SafeArea(
      child: Column(
        children: [
          SizedBox(
            height: 236,
            width: double.infinity,
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  top: -105,
                  right: -72,
                  child: Container(
                    width: 250,
                    height: 250,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.3),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Positioned(
                  bottom: -132,
                  left: -85,
                  child: Container(
                    width: 260,
                    height: 260,
                    decoration: BoxDecoration(
                      color: const Color(0xFFD8D5FF).withValues(alpha: 0.65),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: -18,
                  child: SizedBox(
                    height: 226,
                    child: Image.asset(
                      'assets/images/meditation_hero.png',
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) =>
                          const Center(child: LogoMark(size: 112)),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  left: 12,
                  child: Material(
                    color: Colors.white.withValues(alpha: 0.85),
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: context.tr('back'),
                      onPressed: () {
                        if (context.canPop()) context.pop();
                      },
                      icon: const Icon(LucideIcons.arrowLeft),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(28, 22, 28, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.displayMedium
                          ?.copyWith(
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF20234A),
                          ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.tr('welcome_title'),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: const Color(0xFF72758F),
                      ),
                    ),
                    const SizedBox(height: 22),
                    child,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _BrandArtwork extends StatelessWidget {
  const _BrandArtwork({this.size = 82});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size + 20,
    height: size + 20,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(28),
      boxShadow: [
        BoxShadow(
          color: Tokens.iris.withValues(alpha: 0.14),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
      ],
    ),
    child: Image.asset(
      'assets/images/mindfull_logo.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => LogoMark(size: size * 0.68),
    ),
  );
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});
  @override
  Widget build(BuildContext context) => _AuthTheme(
    child: Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFF9F7FF), Color(0xFFE9EDFF)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: Center(
            child: const _BrandArtwork(size: 168)
                .animate()
                .fadeIn(duration: 350.ms)
                .scale(begin: const Offset(0.88, 0.88)),
          ),
        ),
      ),
    ),
  );
}

class SessionErrorScreen extends ConsumerWidget {
  const SessionErrorScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(sessionProvider).asData?.value;
    final f = st is SessionError ? st.failure : const UnknownFailure();
    return AppScaffold(
      title: context.tr('app_name'),
      child: Column(
        children: [
          const SizedBox(height: 48),
          ErrorState(
            message: failureMessage(context, f),
            requestId: f is ServerFailure ? f.requestId : null,
            onRetry: () => ref.read(sessionProvider.notifier).refresh(),
          ),
          TextButton(
            onPressed: () => ref.read(sessionProvider.notifier).signOut(),
            child: Text(context.tr('log_out')),
          ),
        ],
      ),
    );
  }
}

class BlockedScreen extends ConsumerWidget {
  const BlockedScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => AppScaffold(
    title: context.tr('blocked_title'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 24),
        Text(
          context.tr('blocked_body'),
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: 24),
        SecondaryButton(
          label: context.tr('log_out'),
          onPressed: () => ref.read(sessionProvider.notifier).signOut(),
        ),
      ],
    ),
  );
}

class _LanguageChip extends ConsumerWidget {
  const _LanguageChip();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cur = ref.watch(localeProvider).languageCode;
    const names = {'en': 'EN', 'hi': 'हिंदी', 'kn': 'ಕನ್ನಡ'};
    return PopupMenuButton<String>(
      tooltip: context.tr('language'),
      onSelected: (v) => ref.read(localeProvider.notifier).set(Locale(v)),
      itemBuilder: (_) => [
        for (final e in names.entries)
          PopupMenuItem(value: e.key, child: Text(e.value)),
      ],
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: accent(context).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(LucideIcons.languages, size: 18),
            const SizedBox(width: 8),
            Text(
              names[cur] ?? 'EN',
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ],
        ),
      ),
    );
  }
}

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return _AuthTheme(
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFFF9F7FF), Color(0xFFE8EDFF)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: SafeArea(
            child: Stack(
              children: [
                const Positioned(top: 8, right: 16, child: _LanguageChip()),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 72, 24, 12),
                  child: LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Column(
                          children: [
                            const SizedBox(height: 12),
                            const _BrandArtwork(size: 104),
                            const SizedBox(height: 14),
                            Text(
                              context.tr('welcome_title'),
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodyLarge,
                            ),
                            const SizedBox(height: 42),
                            PrimaryButton(
                              label: context.tr('student_signup'),
                              fullWidth: true,
                              icon: LucideIcons.arrowRight,
                              onPressed: () =>
                                  context.push('/auth/student-signup'),
                            ),
                            const SizedBox(height: 12),
                            SecondaryButton(
                              label: context.tr('welcome_parent'),
                              fullWidth: true,
                              onPressed: () =>
                                  context.push('/auth/parent-start'),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              alignment: WrapAlignment.center,
                              children: [
                                Text(
                                  '${context.tr('account_signin')} ',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                TextButton(
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(44, 44),
                                  ),
                                  onPressed: () => context.push('/auth/login'),
                                  child: Text(context.tr('welcome_login')),
                                ),
                              ],
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(44, 44),
                              ),
                              onPressed: () => context.push('/help'),
                              child: Text(context.tr('get_help')),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController(), _pw = TextEditingController();
  bool _busy = false;
  bool _hidePassword = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authServiceProvider).signIn(_email.text, _pw.text);
      await ref.read(sessionProvider.notifier).refresh(); // routes by role
    } catch (e) {
      if (mounted) setState(() => _error = context.tr(authErrorKey(e)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgot() async {
    if (_email.text.trim().isEmpty) return;
    try {
      await ref.read(authServiceProvider).sendPasswordReset(_email.text);
    } catch (_) {}
    if (mounted) showSnack(context, context.tr('forgot_password'));
  }

  Future<void> _googleLogin() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authServiceProvider).signInGoogle();
      await ref.read(sessionProvider.notifier).refresh();
    } catch (e) {
      if (mounted) setState(() => _error = context.tr(authErrorKey(e)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _AuthTheme(
    child: _AuthFormPage(
      title: context.tr('welcome_login'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: InputDecoration(
              labelText: context.tr('email'),
              prefixIcon: const Icon(LucideIcons.mail),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _pw,
            obscureText: _hidePassword,
            autofillHints: const [AutofillHints.password],
            decoration: InputDecoration(
              labelText: context.tr('password'),
              prefixIcon: const Icon(LucideIcons.lockKeyhole),
              suffixIcon: IconButton(
                tooltip: _hidePassword
                    ? context.tr('show_password')
                    : context.tr('hide_password'),
                onPressed: () => setState(() => _hidePassword = !_hidePassword),
                icon: Icon(
                  _hidePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                ),
              ),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _forgot,
              child: Text(context.tr('forgot_password')),
            ),
          ),
          const SizedBox(height: 12),
          PrimaryButton(
            label: context.tr('welcome_login'),
            fullWidth: true,
            loading: _busy,
            onPressed: _login,
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              context.tr('or'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 12),
          SecondaryButton(
            label: 'Google',
            fullWidth: true,
            icon: LucideIcons.globe,
            onPressed: _busy ? null : _googleLogin,
          ),
          const SizedBox(height: 20),
          Center(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${context.tr('account_signup')} ',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                  onPressed: () => context.push('/auth/student-signup'),
                  child: Text(context.tr('sign_up')),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class StudentSignupScreen extends ConsumerStatefulWidget {
  const StudentSignupScreen({super.key});
  @override
  ConsumerState<StudentSignupScreen> createState() =>
      _StudentSignupScreenState();
}

class _StudentSignupScreenState extends ConsumerState<StudentSignupScreen> {
  final _email = TextEditingController(), _pw = TextEditingController();
  bool _busy = false;
  bool _hidePassword = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await f();
      // Session controller sees the new Firebase user, gets 403 profile_incomplete
      // and routes to /auth/complete-profile.
    } catch (e) {
      if (mounted)
        setState(
          () => _error = e is FirebaseAuthException && e.code == 'weak-password'
              ? context.tr('password')
              : context.tr(authErrorKey(e)),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.read(authServiceProvider);
    return _AuthTheme(
      child: _AuthFormPage(
        title: context.tr('sign_up'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MindProgressBar(value: 0.2),
            const SizedBox(height: 18),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [
                AutofillHints.newUsername,
                AutofillHints.email,
              ],
              decoration: InputDecoration(
                labelText: context.tr('email'),
                prefixIcon: const Icon(LucideIcons.mail),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _pw,
              obscureText: _hidePassword,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(
                labelText: '${context.tr('password')} (8+)',
                prefixIcon: const Icon(LucideIcons.lockKeyhole),
                suffixIcon: IconButton(
                  tooltip: _hidePassword
                      ? context.tr('show_password')
                      : context.tr('hide_password'),
                  onPressed: () =>
                      setState(() => _hidePassword = !_hidePassword),
                  icon: Icon(
                    _hidePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                  ),
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 24),
            PrimaryButton(
              label: context.tr('sign_up'),
              fullWidth: true,
              loading: _busy,
              onPressed: () {
                if (_pw.text.length < 8 || !_email.text.contains('@')) {
                  setState(() => _error = '${context.tr('password')} (8+)');
                  return;
                }
                _run(() async {
                  await auth.signUp(_email.text, _pw.text);
                });
              },
            ),
            const SizedBox(height: 12),
            SecondaryButton(
              label: 'Google',
              fullWidth: true,
              icon: LucideIcons.globe,
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      await auth.signInGoogle();
                    }),
            ),
            const SizedBox(height: 20),
            Center(
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${context.tr('account_signin')} ',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                    ),
                    onPressed: () => context.push('/auth/login'),
                    child: Text(context.tr('welcome_login')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CompleteProfileScreen extends ConsumerStatefulWidget {
  const CompleteProfileScreen({super.key});
  @override
  ConsumerState<CompleteProfileScreen> createState() =>
      _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends ConsumerState<CompleteProfileScreen> {
  final _name = TextEditingController();
  DateTime? _dob;
  int _step = 0;
  bool _busy = false;
  String? _error;

  int? get _age {
    final d = _dob;
    if (d == null) return null;
    final n = DateTime.now();
    var a = n.year - d.year;
    if (n.month < d.month || (n.month == d.month && n.day < d.day)) a--;
    return a;
  }

  Future<void> _pickDob() async {
    var picked = _dob ?? DateTime(DateTime.now().year - 18, 1, 1);
    await showModalBottomSheet<void>(
      context: context,
      builder: (_) => SizedBox(
        height: 320,
        child: Column(
          children: [
            Expanded(
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.date,
                initialDateTime: picked,
                maximumDate: DateTime.now(),
                minimumDate: DateTime(1950),
                onDateTimeChanged: (d) => picked = d,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: PrimaryButton(
                label: context.tr('done'),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ],
        ),
      ),
    );
    setState(() => _dob = picked);
  }

  Future<void> _next() async {
    final age = _age;
    if (_name.text.trim().isEmpty || age == null) return;
    if (age < 15) {
      setState(
        () => _error = context.tr('under_15'),
      ); // backend enforces the same rule
      return;
    }
    setState(() {
      _step = 1;
      _error = null;
    });
  }

  Future<void> _register() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final tz = await FlutterTimezone.getLocalTimezone();
      final d = _dob!;
      await ref
          .read(reposProvider)
          .registerProfile(
            displayName: _name.text.trim(),
            dateOfBirth:
                '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
            locale: ref.read(localeProvider).languageCode,
            timezone: tz,
          );
      await ref
          .read(authServiceProvider)
          .refreshToken(); // role claim now present
      await ref.read(sessionProvider.notifier).refresh();
    } catch (e) {
      if (mounted) setState(() => _error = failureMessage(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final minor = (_age ?? 18) < 18;
    return AppScaffold(
      title: context.tr(_step == 0 ? 'about_you' : 'privacy_title'),
      actions: [
        TextButton(
          onPressed: () => ref.read(sessionProvider.notifier).signOut(),
          child: Text(context.tr('log_out')),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 16),
          MindProgressBar(value: _step == 0 ? 0.5 : 0.9),
          const SizedBox(height: 24),
          if (_step == 0) ...[
            TextField(
              controller: _name,
              decoration: InputDecoration(labelText: context.tr('nickname')),
            ),
            const SizedBox(height: 16),
            InkWell(
              borderRadius: BorderRadius.circular(Tokens.rInput),
              onTap: _pickDob,
              child: InputDecorator(
                decoration: InputDecoration(labelText: context.tr('dob')),
                child: Text(
                  _dob == null
                      ? '—'
                      : '${_dob!.day}/${_dob!.month}/${_dob!.year}',
                ),
              ),
            ),
            const SizedBox(height: 16),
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
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  _error!,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
            const SizedBox(height: 24),
            PrimaryButton(label: context.tr('continue'), onPressed: _next),
          ] else ...[
            SoftCard(
              tint: Tint.lavender,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('privacy_body'),
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  if (minor) ...[
                    const SizedBox(height: 12),
                    Text(
                      context.tr('privacy_minor'),
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ],
                ],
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
              label: context.tr('accept'),
              loading: _busy,
              onPressed: _register,
            ),
            TextButton(
              onPressed: () => setState(() => _step = 0),
              child: Text(context.tr('back')),
            ),
          ],
        ],
      ),
    );
  }
}

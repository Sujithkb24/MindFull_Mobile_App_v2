import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories.dart';
import '../network/failures.dart';
import '../providers.dart';
import 'session_state.dart';

/// Combines the Firebase user with GET /auth/me into one SessionState that drives
/// routing. The app never trusts local state for access.
class SessionController extends AsyncNotifier<SessionState> {
  StreamSubscription<dynamic>? _sub;

  @override
  Future<SessionState> build() async {
    final auth = ref.read(authServiceProvider);
    // Re-resolve when the Firebase user (or its token) changes.
    _sub = auth.idTokenChanges.skip(1).listen((_) => refresh());
    ref.onDispose(() => _sub?.cancel());
    return _resolve();
  }

  Future<SessionState> _resolve() async {
    final user = ref.read(authServiceProvider).currentUser;
    if (user == null) return const SignedOut();
    try {
      final me = await ref.read(reposProvider).me();
      return switch ((me.role, me.status)) {
        (_, 'suspended') || (_, 'deletion_pending') => Blocked(me.status),
        ('student', 'pending_guardian_consent') => StudentPendingGuardian(me),
        ('student', 'active') =>
          me.onboardingCompleted ? StudentActive(me) : StudentOnboarding(me),
        ('parent', 'active') => ParentActive(me),
        _ => const SessionError(UnknownFailure()),
      };
    } on ForbiddenFailure catch (e) {
      if (e.code == 'profile_incomplete') return const NeedsProfile();
      if (e.code == 'guardian_consent_required') {
        // Consent was withdrawn: the account returns to waiting.
        final me = await _tryMe();
        return me == null ? SessionError(e) : StudentPendingGuardian(me);
      }
      return SessionError(e);
    } on UnauthorizedFailure {
      await signOut();
      return const SignedOut();
    } on AppFailure catch (f) {
      return SessionError(f);
    }
  }

  Future<dynamic> _tryMe() async {
    try {
      return await ref.read(reposProvider).me();
    } catch (_) {
      return null;
    }
  }

  Future<void> refresh() async {
    final next = await _resolve();
    if (!ref.mounted) return;
    state = AsyncData(next);
    if (next is StudentActive || next is ParentActive) {
      ref.read(outboxProvider).resume();
    }
  }

  /// Sign-out clears personal data, then signs out of Firebase.
  Future<void> signOut() async {
    final db = ref.read(databaseProvider);
    try {
      final deviceId = ref.read(prefsProvider).getString('deviceId');
      if (deviceId != null) {
        await ref.read(reposProvider).unregisterDevice(deviceId);
      }
    } catch (_) {}
    await db.wipe();
    await ref.read(authServiceProvider).signOut();
    ref.read(faceCheckinDoneProvider.notifier).reset();
    if (ref.mounted) state = const AsyncData(SignedOut());
  }
}

final sessionProvider =
    AsyncNotifierProvider<SessionController, SessionState>(SessionController.new);

/// Convenience: current session state, Booting while loading.
SessionState sessionValue(WidgetRef ref) =>
    ref.watch(sessionProvider).asData?.value ?? const Booting();

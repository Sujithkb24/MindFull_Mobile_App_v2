import '../network/failures.dart';

/// Result of GET /auth/me. Parsing is tolerant because the exact shape is
/// published in the backend OpenAPI file (backend gap 9).
class MeDto {
  MeDto(this.raw);
  final Map<String, dynamic> raw;

  String get uid => (raw['uid'] ?? raw['id'] ?? '').toString();
  String get role => (raw['role'] ?? '').toString();
  String get status => (raw['status'] ?? '').toString();
  String get displayName => (raw['displayName'] ?? raw['name'] ?? '').toString();
  String? get alias => raw['alias']?.toString();
  String? get dateOfBirth => raw['dateOfBirth']?.toString();
  String get locale => (raw['locale'] ?? 'en').toString();
  String? get policyVersion => raw['policyVersion']?.toString();
  String? get acceptedPolicyVersion =>
      (raw['acceptedPolicyVersion'] ?? raw['policyAcceptedVersion'])?.toString();
  Map<String, dynamic>? get counsellor =>
      raw['counsellor'] is Map ? Map<String, dynamic>.from(raw['counsellor'] as Map) : null;

  bool get onboardingCompleted {
    final v = raw['onboardingCompleted'] ??
        (raw['onboarding'] is Map ? (raw['onboarding'] as Map)['completed'] : null);
    return v == true;
  }

  bool get policyUpdateNeeded =>
      policyVersion != null &&
      acceptedPolicyVersion != null &&
      policyVersion != acceptedPolicyVersion;

  int? get age {
    final d = DateTime.tryParse(dateOfBirth ?? '');
    if (d == null) return null;
    final n = DateTime.now();
    var a = n.year - d.year;
    if (n.month < d.month || (n.month == d.month && n.day < d.day)) a--;
    return a;
  }

  bool get isAdult => (age ?? 0) >= 18;
}

sealed class SessionState {
  const SessionState();
}

class Booting extends SessionState {
  const Booting();
}

class SignedOut extends SessionState {
  const SignedOut();
}

class NeedsProfile extends SessionState {
  const NeedsProfile();
}

class StudentPendingGuardian extends SessionState {
  final MeDto me;
  const StudentPendingGuardian(this.me);
}

class StudentOnboarding extends SessionState {
  final MeDto me;
  const StudentOnboarding(this.me);
}

class StudentActive extends SessionState {
  final MeDto me;
  const StudentActive(this.me);
}

class ParentActive extends SessionState {
  final MeDto me;
  const ParentActive(this.me);
}

class Blocked extends SessionState {
  final String reason;
  const Blocked(this.reason);
}

class SessionError extends SessionState {
  final AppFailure failure;
  const SessionError(this.failure);
}

MeDto? meOf(SessionState s) => switch (s) {
      StudentPendingGuardian(:final me) => me,
      StudentOnboarding(:final me) => me,
      StudentActive(:final me) => me,
      ParentActive(:final me) => me,
      _ => null,
    };

/// One pure function maps the session state to the allowed area, so the rules are
/// easy to unit test. /help is reachable in every state.
String? redirectFor(SessionState s, String loc, {bool faceCheckinDone = true}) {
  if (loc.startsWith('/help')) return null;
  final target = switch (s) {
    Booting() => '/splash',
    SignedOut() => loc.startsWith('/auth') ? null : '/auth/welcome',
    // Parents who just verified their phone stay on the parent registration screen.
    NeedsProfile() => (loc.startsWith('/auth/complete') || loc.startsWith('/auth/parent'))
        ? null
        : '/auth/complete-profile',
    StudentPendingGuardian() => '/guardian-pending',
    StudentOnboarding() => '/onboarding',
    StudentActive() => () {
        if (!faceCheckinDone) {
          return loc == '/s/face-checkin' ? null : '/s/face-checkin';
        }
        if (loc == '/s/face-checkin') return '/s/home';
        return loc.startsWith('/s/') ? null : '/s/home';
      }(),
    ParentActive() => loc.startsWith('/p/') ? null : '/p/home',
    Blocked() => '/blocked',
    SessionError() => '/session-error',
  };
  if (target == null) return null;
  return target == loc ? null : target;
}

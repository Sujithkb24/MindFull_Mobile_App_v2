import 'package:flutter_test/flutter_test.dart';
import 'package:mindfull_app/core/auth/session_state.dart';
import 'package:mindfull_app/core/notifications/notification_service.dart';
import 'package:mindfull_app/core/storage/outbox_service.dart';
import 'package:mindfull_app/features/auth/parent_auth_screens.dart';
import 'package:mindfull_app/features/counselling/counselling_screens.dart';

void main() {
  final me = MeDto({'role': 'student', 'status': 'active'});

  test('help is reachable in every session state', () {
    for (final s in [const SignedOut(), const Booting(), StudentPendingGuardian(me), const Blocked('suspended')]) {
      expect(redirectFor(s, '/help'), isNull);
      expect(redirectFor(s, '/help/breathe'), isNull);
    }
  });

  test('routing by session state', () {
    expect(redirectFor(const SignedOut(), '/s/home'), '/auth/welcome');
    expect(redirectFor(const SignedOut(), '/auth/login'), isNull);
    expect(redirectFor(StudentPendingGuardian(me), '/s/home'), '/guardian-pending');
    expect(redirectFor(StudentActive(me), '/guardian-pending'), '/s/home');
    expect(redirectFor(ParentActive(me), '/s/home'), '/p/home');
    expect(redirectFor(StudentActive(me), '/s/mind'), isNull);
  });

  test('outbox backoff grows then caps at 6 hours', () {
    expect(OutboxService.backoff(0), const Duration(seconds: 30));
    expect(OutboxService.backoff(2), const Duration(minutes: 10));
    expect(OutboxService.backoff(99), const Duration(hours: 6));
  });

  test('notification routes are allow-listed and role aware', () {
    expect(routeForNotification('parent_crisis', {'studentId': 'abc'}, isParent: true), '/p/crisis/abc');
    expect(routeForNotification('parent_crisis', {'studentId': '../x'}, isParent: true), isNull);
    expect(routeForNotification('parent_crisis', {'studentId': 'abc'}, isParent: false), isNull);
    expect(routeForNotification('unknown', {}, isParent: false), isNull);
  });

  test('phone numbers default to +91', () {
    expect(normalisePhone('98765 43210'), '+919876543210');
    expect(normalisePhone('09876543210'), '+919876543210');
    expect(normalisePhone('+14155550100'), '+14155550100');
  });

  test('join window: 10 min before start to 30 min after end', () {
    final start = DateTime(2026, 11, 5, 10);
    final a = {'startAt': start.toIso8601String(), 'endAt': start.add(const Duration(minutes: 50)).toIso8601String()};
    expect(canJoin(a, start.subtract(const Duration(minutes: 11))), isFalse);
    expect(canJoin(a, start.subtract(const Duration(minutes: 9))), isTrue);
    expect(canJoin(a, start.add(const Duration(minutes: 79))), isTrue);
    expect(canJoin(a, start.add(const Duration(minutes: 81))), isFalse);
  });
}

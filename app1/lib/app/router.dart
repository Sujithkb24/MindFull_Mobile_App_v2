import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/session_controller.dart';
import '../core/auth/session_state.dart';
import '../core/providers.dart';
import '../core/support/support_ui.dart';
import '../features/activity/activity_screen.dart';
import '../features/auth/auth_screens.dart';
import '../features/auth/guardian_pending_screen.dart';
import '../features/auth/parent_auth_screens.dart';
import '../features/call/call_screen.dart';
import '../features/chat/chat_screens.dart';
import '../features/counselling/counselling_screens.dart';
import '../features/games/calm_balance.dart';
import '../features/games/focus_garden.dart';
import '../features/games/play_hub_screen.dart';
import '../features/games/steady_breath.dart';
import '../features/home/home_screen.dart';
import '../features/home/student_shell.dart';
import '../features/me/me_screen.dart';
import '../features/mind/assessment_screens.dart';
import '../features/mind/face_checkin_screen.dart';
import '../features/mind/mind_hub_screen.dart';
import '../features/mind/mood_screens.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/parent/parent_screens.dart';
import '../features/parent/parent_shell.dart';
import '../features/recommendations/recommendations_screen.dart';
import '../features/settings/settings_screens.dart';

final _rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// Notifies go_router to re-run `redirect` whenever the session state changes.
class _SessionRefresh extends ChangeNotifier {
  _SessionRefresh(Ref ref) {
    ref.listen(sessionProvider, (_, __) => notifyListeners());
    ref.listen(faceCheckinDoneProvider, (_, __) => notifyListeners());
    _splashTimer = Timer(const Duration(milliseconds: 900), () {
      _minimumSplashElapsed = true;
      notifyListeners();
    });
  }

  Timer? _splashTimer;
  bool _minimumSplashElapsed = false;
  bool get minimumSplashElapsed => _minimumSplashElapsed;

  @override
  void dispose() {
    _splashTimer?.cancel();
    super.dispose();
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _SessionRefresh(ref);
  final router = GoRouter(
    navigatorKey: _rootKey,
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, state) {
      final s = ref.read(sessionProvider).asData?.value ?? const Booting();
      final faceDone = ref.read(faceCheckinDoneProvider);
      if (state.uri.path == '/splash' &&
          s is! Booting &&
          !refresh.minimumSplashElapsed) {
        return null;
      }
      return redirectFor(s, state.uri.path, faceCheckinDone: faceDone);
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, __) => const SplashScreen()),
      GoRoute(
        path: '/session-error',
        builder: (_, __) => const SessionErrorScreen(),
      ),
      GoRoute(path: '/blocked', builder: (_, __) => const BlockedScreen()),
      GoRoute(
        path: '/help',
        builder: (_, __) => const HelpScreen(),
        routes: [
          // Offline-capable breathing exercise inside Get help (no score upload).
          GoRoute(
            path: 'breathe',
            builder: (_, __) => const SteadyBreathScreen(submit: false),
          ),
        ],
      ),
      GoRoute(path: '/auth/welcome', builder: (_, __) => const WelcomeScreen()),
      GoRoute(path: '/auth/login', builder: (_, __) => const LoginScreen()),
      GoRoute(
        path: '/auth/student-signup',
        builder: (_, __) => const StudentSignupScreen(),
      ),
      GoRoute(
        path: '/auth/complete-profile',
        builder: (_, __) => const CompleteProfileScreen(),
      ),
      GoRoute(
        path: '/auth/parent-start',
        builder: (_, __) => const ParentStartScreen(),
      ),
      GoRoute(
        path: '/auth/parent-verify',
        builder: (_, s) => ParentVerifyScreen(args: s.extra as ParentOtpArgs?),
      ),
      GoRoute(
        path: '/auth/parent-register',
        builder: (_, s) => ParentRegisterScreen(inviteCode: s.extra as String?),
      ),
      GoRoute(
        path: '/guardian-pending',
        builder: (_, __) => const GuardianPendingScreen(),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (_, __) => const OnboardingScreen(),
      ),

      // Full-screen call, outside the student shell.
      GoRoute(
        path: '/s/call/:roomId',
        parentNavigatorKey: _rootKey,
        builder: (_, s) => CallScreen(roomId: s.pathParameters['roomId']!),
      ),
      GoRoute(
        path: '/s/face-checkin',
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const FaceCheckinScreen(),
      ),

      // ---------- Student shell ----------
      StatefulShellRoute.indexedStack(
        builder: (_, __, shell) => StudentShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/s/home', builder: (_, __) => const HomeScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/s/mind',
                builder: (_, __) => const MindHubScreen(),
                routes: [
                  GoRoute(
                    path: 'mood/new',
                    builder: (_, __) => const MoodCheckInScreen(),
                  ),
                  GoRoute(
                    path: 'mood',
                    builder: (_, __) => const MindHubScreen(),
                  ),
                  GoRoute(
                    path: 'assessments',
                    builder: (_, __) => const AssessmentListScreen(),
                    routes: [
                      GoRoute(
                        path: ':id',
                        builder: (_, s) => QuestionnaireScreen(
                          instrumentId: s.pathParameters['id']!,
                        ),
                        routes: [
                          GoRoute(
                            path: 'result',
                            builder: (_, s) => AssessmentResultScreen(
                              instrumentId: s.pathParameters['id']!,
                              result: s.extra as Map<String, dynamic>?,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/s/chat',
                builder: (_, __) => const ChatSessionsScreen(),
                routes: [
                  GoRoute(
                    path: ':sessionId',
                    builder: (_, s) =>
                        ChatScreen(sessionId: s.pathParameters['sessionId']!),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/s/play',
                builder: (_, __) => const PlayHubScreen(),
                routes: [
                  GoRoute(
                    path: 'calm_balance',
                    builder: (_, __) => const CalmBalanceScreen(),
                  ),
                  GoRoute(
                    path: 'steady_breath',
                    builder: (_, __) => const SteadyBreathScreen(),
                  ),
                  GoRoute(
                    path: 'focus_garden',
                    builder: (_, __) => const FocusGardenScreen(),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/s/me',
                builder: (_, __) => const MeScreen(),
                routes: [
                  GoRoute(
                    path: 'recommendations',
                    builder: (_, __) => const RecommendationsScreen(),
                    routes: [
                      GoRoute(
                        path: 'activity',
                        parentNavigatorKey: _rootKey,
                        builder: (_, state) {
                          final extra = state.extra;
                          return ActivityRecommendationScreen(
                            suggestion: extra is Map
                                ? Map<String, dynamic>.from(extra)
                                : const {},
                          );
                        },
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'activity',
                    builder: (_, __) => const ActivityScreen(),
                  ),
                  GoRoute(
                    path: 'counselling',
                    builder: (_, __) => const CounsellingScreen(),
                    routes: [
                      GoRoute(
                        path: 'request',
                        builder: (_, s) => CounsellingRequestScreen(
                          urgent: s.uri.queryParameters['urgent'] == '1',
                        ),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'notifications',
                    builder: (_, __) => const NotificationsScreen(),
                  ),
                  GoRoute(
                    path: 'settings',
                    builder: (_, __) => const SettingsScreen(),
                    routes: [
                      GoRoute(
                        path: 'sharing',
                        builder: (_, __) => const SharingScreen(),
                      ),
                      GoRoute(
                        path: 'guardians',
                        builder: (_, __) => const StudentGuardiansScreen(),
                      ),
                      GoRoute(
                        path: 'sync',
                        builder: (_, __) => const SyncProblemsScreen(),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),

      // ---------- Parent shell ----------
      StatefulShellRoute.indexedStack(
        builder: (_, __, shell) => ParentShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/p/home',
                builder: (_, __) => const ParentHomeScreen(),
              ),
              GoRoute(
                path: '/p/child/:studentId',
                builder: (_, s) => ChildProgressScreen(
                  studentId: s.pathParameters['studentId']!,
                ),
                routes: [
                  GoRoute(
                    path: 'history',
                    builder: (_, s) => ChildHistoryScreen(
                      studentId: s.pathParameters['studentId']!,
                    ),
                  ),
                  GoRoute(
                    path: 'consent',
                    builder: (_, s) => ChildConsentScreen(
                      studentId: s.pathParameters['studentId']!,
                    ),
                  ),
                ],
              ),
              GoRoute(
                path: '/p/crisis/:studentId',
                builder: (_, s) => CrisisNoticeScreen(
                  studentId: s.pathParameters['studentId']!,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/p/notifications',
                builder: (_, __) => const NotificationsScreen(parent: true),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/p/support',
                builder: (_, __) => const ParentSupportScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/p/settings',
                builder: (_, __) => const ParentSettingsScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

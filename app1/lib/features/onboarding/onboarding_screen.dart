import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/auth/session_controller.dart';
import '../../core/auth/session_state.dart';
import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/providers.dart';
import '../../core/ui/components.dart';
import '../../core/ui/failure_message.dart';
import '../../core/ui/tokens.dart';
import '../activity/health_sync_service.dart';
import '../recommendations/recommendations_screen.dart';
import '../settings/scope_keys.dart';

const _goalKeys = [
  'reduce_stress',
  'sleep_better',
  'focus',
  'mindfulness',
  'stay_active',
];
const _contentKeys = ['video', 'audio', 'book', 'exercise'];

class _OnbQuestion {
  const _OnbQuestion({
    required this.id,
    required this.titleKey,
    required this.optionKeys,
    this.multi = false,
  });
  final String id;
  final String titleKey;
  final List<String> optionKeys;
  final bool multi;
}

const _wellbeingQuestions = <_OnbQuestion>[
  _OnbQuestion(
    id: 'mood_lately',
    titleKey: 'onb_q1_title',
    optionKeys: [
      'onb_q1_happy_positive',
      'onb_q1_calm_peaceful',
      'onb_q1_mostly_okay',
      'onb_q1_stressed_overwhelmed',
      'onb_q1_sad_low',
      'onb_q1_anxious_worried',
      'onb_q1_emotionally_exhausted',
      'onb_q1_confused_unsure',
    ],
  ),
  _OnbQuestion(
    id: 'happy_frequency',
    titleKey: 'onb_q2_title',
    optionKeys: [
      'onb_q2_almost_always',
      'onb_q2_often',
      'onb_q2_sometimes',
      'onb_q2_rarely',
      'onb_q2_never',
    ],
  ),
  _OnbQuestion(
    id: 'energy_level',
    titleKey: 'onb_q3_title',
    optionKeys: [
      'onb_q3_very_energetic',
      'onb_q3_fairly_energetic',
      'onb_q3_normal',
      'onb_q3_low_energy',
      'onb_q3_completely_drained',
    ],
  ),
  _OnbQuestion(
    id: 'relax_ability',
    titleKey: 'onb_q4_title',
    optionKeys: [
      'onb_q4_relax_easily',
      'onb_q4_usually_relax',
      'onb_q4_sometimes_struggle',
      'onb_q4_frequently_restless',
      'onb_q4_almost_always_tense',
    ],
  ),
  _OnbQuestion(
    id: 'sleep_quality',
    titleKey: 'onb_q5_title',
    optionKeys: [
      'onb_q5_very_good',
      'onb_q5_mostly_good',
      'onb_q5_irregular',
      'onb_q5_frequently_disturbed',
      'onb_q5_very_poor',
    ],
  ),
  _OnbQuestion(
    id: 'wellbeing_affectors',
    titleKey: 'onb_q6_title',
    multi: true,
    optionKeys: [
      'onb_q6_academic_work',
      'onb_q6_relationships',
      'onb_q6_family',
      'onb_q6_financial',
      'onb_q6_future_career',
      'onb_q6_loneliness',
      'onb_q6_health_personal',
      'onb_q6_nothing',
      'onb_q6_not_sure',
    ],
  ),
  _OnbQuestion(
    id: 'coping_response',
    titleKey: 'onb_q7_title',
    optionKeys: [
      'onb_q7_talk_someone',
      'onb_q7_solve_myself',
      'onb_q7_distract',
      'onb_q7_keep_inside',
      'onb_q7_overthink',
      'onb_q7_avoid',
    ],
  ),
  _OnbQuestion(
    id: 'social_connection',
    titleKey: 'onb_q8_title',
    optionKeys: [
      'onb_q8_very_connected',
      'onb_q8_somewhat_connected',
      'onb_q8_neutral',
      'onb_q8_little_disconnected',
      'onb_q8_very_lonely',
    ],
  ),
  _OnbQuestion(
    id: 'support_need',
    titleKey: 'onb_q9_title',
    optionKeys: [
      'onb_q9_managing_stress',
      'onb_q9_understanding_emotions',
      'onb_q9_improving_mood',
      'onb_q9_reducing_overthinking',
      'onb_q9_building_confidence',
      'onb_q9_sleep_routines',
      'onb_q9_finding_motivation',
      'onb_q9_healthier_habits',
      'onb_q9_someone_to_talk',
    ],
  ),
  _OnbQuestion(
    id: 'feel_better_activities',
    titleKey: 'onb_q10_title',
    multi: true,
    optionKeys: [
      'onb_q10_music',
      'onb_q10_exercise',
      'onb_q10_meditation',
      'onb_q10_reading',
      'onb_q10_talking',
      'onb_q10_art',
      'onb_q10_walking',
      'onb_q10_gaming',
    ],
  ),
];

/// New-user onboarding. Draft is persisted in app_kv so progress survives restarts.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const _draftKey = 'onboarding_draft';
  // 0 welcome,1 goals,2 prefs,3 studies,4 activity goals, 5-14 wellbeing Qs, 15 sharing, 16 health, 17 alias, 18 finish
  static const _baseBeforeQuestions = 5;
  static const _questionCount = 10;
  static const _steps =
      _baseBeforeQuestions + _questionCount + 4; // +sharing,health,alias,finish
  int _step = 0;
  bool _busy = false;
  bool _generatingRecs = false;
  String? _error;

  final _goals = <String>{};
  final _content = <String>{'video', 'exercise'};
  final _contentLangs = <String>{'en'};
  String _chatLang = 'auto';
  TimeOfDay _reminder = const TimeOfDay(hour: 20, minute: 0);
  final _course = TextEditingController(),
      _year = TextEditingController(),
      _residence = TextEditingController();
  int _stepGoal = 6000;
  double _sleepGoal = 7.5;
  final _scopes = <String, bool>{
    for (final k in [...counsellorScopes, ...parentScopes]) k: false,
  };
  String _alias = '';
  bool _healthConnected = false;
  bool _healthBusy = false;
  bool _healthNeedsInstall = false;
  String? _healthError;

  // wellbeing answers: single => String, multi => List<String>
  final Map<String, dynamic> _wellbeing = {
    for (final q in _wellbeingQuestions) q.id: q.multi ? <String>[] : null,
  };

  @override
  void initState() {
    super.initState();
    _restore();
    final me = meOf(ref.read(sessionProvider).asData?.value ?? const Booting());
    _alias = me?.alias ?? '';
  }

  Future<void> _restore() async {
    final raw = await ref.read(databaseProvider).kvGet(_draftKey);
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      setState(() {
        _step = (j['step'] as int?) ?? 0;
        _goals
          ..clear()
          ..addAll(List<String>.from(j['goals'] ?? const []));
        _content
          ..clear()
          ..addAll(
            List<String>.from(j['content'] ?? const ['video', 'exercise']),
          );
        _contentLangs
          ..clear()
          ..addAll(List<String>.from(j['contentLangs'] ?? const ['en']));
        _chatLang = (j['chatLang'] ?? 'auto').toString();
        _stepGoal = (j['stepGoal'] as int?) ?? 6000;
        _sleepGoal = ((j['sleepGoal'] as num?) ?? 7.5).toDouble();
        _course.text = (j['course'] ?? '').toString();
        _year.text = (j['year'] ?? '').toString();
        _residence.text = (j['residence'] ?? '').toString();
        final wb = j['wellbeing'];
        if (wb is Map) {
          for (final q in _wellbeingQuestions) {
            final v = wb[q.id];
            if (q.multi) {
              _wellbeing[q.id] = v is List ? List<String>.from(v) : <String>[];
            } else if (v is String) {
              _wellbeing[q.id] = v;
            }
          }
        }
      });
    } catch (_) {}
  }

  Future<void> _saveDraft() => ref
      .read(databaseProvider)
      .kvSet(
        _draftKey,
        jsonEncode({
          'step': _step,
          'goals': _goals.toList(),
          'content': _content.toList(),
          'contentLangs': _contentLangs.toList(),
          'chatLang': _chatLang,
          'stepGoal': _stepGoal,
          'sleepGoal': _sleepGoal,
          'course': _course.text,
          'year': _year.text,
          'residence': _residence.text,
          'wellbeing': _wellbeing,
        }),
      );

  bool get _isAdult =>
      (meOf(
        ref.read(sessionProvider).asData?.value ?? const Booting(),
      )?.isAdult) ??
      false;

  bool _isQuestionStep(int step) =>
      step >= _baseBeforeQuestions &&
      step < _baseBeforeQuestions + _questionCount;

  _OnbQuestion _questionForStep(int step) =>
      _wellbeingQuestions[step - _baseBeforeQuestions];

  void _go(int delta) {
    setState(() {
      _step = (_step + delta).clamp(0, _steps - 1);
      _error = null;
    });
    _saveDraft();
  }

  Future<void> _next() async {
    // When leaving the last wellbeing question (activities), generate recommendations.
    if (_isQuestionStep(_step) &&
        _questionForStep(_step).id == 'feel_better_activities') {
      await _generateRecommendations();
    }
    _go(1);
  }

  Future<void> _generateRecommendations() async {
    if (_generatingRecs) return;
    setState(() => _generatingRecs = true);
    try {
      // Save a lightweight local mood signal from Q1 so recs have context even offline.
      final moodMap = {
        'onb_q1_happy_positive': 5,
        'onb_q1_calm_peaceful': 4,
        'onb_q1_mostly_okay': 3,
        'onb_q1_stressed_overwhelmed': 2,
        'onb_q1_sad_low': 1,
        'onb_q1_anxious_worried': 2,
        'onb_q1_emotionally_exhausted': 2,
        'onb_q1_confused_unsure': 2,
      };
      final moodKey = _wellbeing['mood_lately'] as String?;
      final mood = moodMap[moodKey];
      if (mood != null) {
        final tags =
            <String>[
                  ...List<String>.from(
                    _wellbeing['wellbeing_affectors'] as List? ?? const [],
                  ),
                  ...List<String>.from(
                    _wellbeing['feel_better_activities'] as List? ?? const [],
                  ),
                ]
                .take(6)
                .map(
                  (e) => e
                      .replaceFirst('onb_q6_', '')
                      .replaceFirst('onb_q10_', ''),
                )
                .toList();
        await ref.read(reposProvider).logMood(mood: mood, tags: tags);
      }
      await ref.read(reposProvider).recommendations(force: true);
      ref.invalidate(recommendationsProvider);
    } catch (e, st) {
      developer.log(
        'Onboarding recommendation generation failed',
        error: e,
        stackTrace: st,
        name: 'Onboarding',
      );
      // Non-blocking: recommendations screen will retry.
    } finally {
      if (mounted) setState(() => _generatingRecs = false);
    }
  }

  Future<void> _connectHealth() async {
    setState(() {
      _healthBusy = true;
      _healthError = null;
      _healthNeedsInstall = false;
    });
    try {
      final service = ref.read(healthSyncProvider);
      if (!await service.available()) {
        if (mounted) {
          setState(() {
            _healthNeedsInstall = true;
            _healthError = context.tr('health_unavailable');
          });
        }
        return;
      }
      final connected = await service.connect();
      if (!mounted) return;
      setState(() {
        _healthConnected = connected;
        if (!connected) {
          _healthError = context.tr('health_permission_denied');
        }
      });
    } catch (error, stackTrace) {
      developer.log(
        'Could not connect Health Connect during onboarding.',
        error: error,
        stackTrace: stackTrace,
        name: 'OnboardingScreen',
      );
      if (mounted) {
        setState(() => _healthError = context.tr('generic_error'));
      }
    } finally {
      if (mounted) setState(() => _healthBusy = false);
    }
  }

  Future<void> _installHealthConnect() async {
    setState(() {
      _healthBusy = true;
      _healthError = null;
    });
    try {
      await ref.read(healthSyncProvider).installProvider();
    } catch (error, stackTrace) {
      developer.log(
        'Could not open Health Connect installation.',
        error: error,
        stackTrace: stackTrace,
        name: 'OnboardingScreen',
      );
      if (mounted) {
        setState(() => _healthError = context.tr('generic_error'));
      }
    } finally {
      if (mounted) setState(() => _healthBusy = false);
    }
  }

  Future<void> _finish() async {
    final yearText = _year.text.trim();
    final yearOfStudy = yearText.isEmpty ? null : int.tryParse(yearText);
    if (yearText.isNotEmpty &&
        (yearOfStudy == null || yearOfStudy < 1 || yearOfStudy > 10)) {
      setState(() {
        _step = 3;
        _error = context.tr('invalid_study_year');
      });
      return;
    }

    final residence = _residence.text.trim();
    if (residence.isNotEmpty &&
        !const {'hostel', 'home', 'other'}.contains(residence)) {
      setState(() {
        _step = 3;
        _error = context.tr('select_residence_option');
      });
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repos = ref.read(reposProvider);
      final wellbeing = <String, dynamic>{};
      for (final q in _wellbeingQuestions) {
        final v = _wellbeing[q.id];
        if (q.multi) {
          final list = List<String>.from(v as List? ?? const []);
          if (list.isNotEmpty) wellbeing[q.id] = list;
        } else if (v is String && v.isNotEmpty) {
          wellbeing[q.id] = v;
        }
      }
      await repos.saveOnboarding({
        'goals': _goals.toList(),
        'preferences': {
          'contentTypes': _content.toList(),
          'languages': _contentLangs.toList(),
          'chatLanguage': _chatLang,
          'reminderTime':
              '${_reminder.hour.toString().padLeft(2, '0')}:${_reminder.minute.toString().padLeft(2, '0')}',
        },
        'activityGoals': {'dailySteps': _stepGoal, 'sleepHours': _sleepGoal},
        if (_course.text.trim().isNotEmpty) 'course': _course.text.trim(),
        if (yearOfStudy != null) 'yearOfStudy': yearOfStudy,
        if (residence.isNotEmpty) 'residence': residence,
        if (wellbeing.isNotEmpty) 'wellbeing': wellbeing,
      });
      final scopes = Map<String, bool>.from(_scopes);
      if (!_isAdult) {
        scopes.removeWhere((k, _) => parentScopes.contains(k));
      }
      await repos.saveConsents({'scopes': scopes});
      await ref.read(databaseProvider).kvDelete(_draftKey);
      await ref.read(sessionProvider.notifier).refresh(); // lands on Home
    } catch (e) {
      if (mounted) setState(() => _error = failureMessage(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _stepHeader(
    BuildContext context,
    String title, {
    String? subtitle,
    IconData? icon,
  }) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: accent(context).withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: accent(context), size: 24),
          ),
          const SizedBox(height: 18),
        ],
        Text(
          title,
          style: t.displayMedium?.copyWith(fontSize: 26, height: 1.25),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 10),
          Text(subtitle, style: t.bodyLarge?.copyWith(height: 1.6)),
        ],
      ],
    );
  }

  Widget _optionTile({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    bool multi = false,
  }) {
    final a = accent(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            color: selected
                ? a.withValues(alpha: 0.10)
                : Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? a : ink(context).withValues(alpha: 0.10),
              width: selected ? 1.6 : 1,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: a.withValues(alpha: 0.10),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ]
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.02),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: ink(context),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: multi ? BoxShape.rectangle : BoxShape.circle,
                  borderRadius: multi ? BorderRadius.circular(6) : null,
                  color: selected ? a : Colors.transparent,
                  border: Border.all(
                    color: selected ? a : ink(context).withValues(alpha: 0.25),
                    width: 1.6,
                  ),
                ),
                child: selected
                    ? Icon(
                        multi ? LucideIcons.check : LucideIcons.circle,
                        size: multi ? 14 : 10,
                        color: Colors.white,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _questionBody(BuildContext context, _OnbQuestion q) {
    final selected = _wellbeing[q.id];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _stepHeader(
          context,
          context.tr(q.titleKey),
          subtitle: context.tr('onb_optional_hint'),
          icon: LucideIcons.heartHandshake,
        ),
        const SizedBox(height: 24),
        for (final key in q.optionKeys)
          _optionTile(
            label: context.tr(key),
            multi: q.multi,
            selected: q.multi
                ? (selected as List).contains(key)
                : selected == key,
            onTap: () {
              setState(() {
                if (q.multi) {
                  final list = List<String>.from(selected as List);
                  list.contains(key) ? list.remove(key) : list.add(key);
                  _wellbeing[q.id] = list;
                } else {
                  _wellbeing[q.id] = selected == key ? null : key;
                }
              });
              _saveDraft();
            },
          ),
      ],
    );
  }

  Widget _stepBody(BuildContext context) {
    final t = Theme.of(context).textTheme;
    if (_isQuestionStep(_step)) {
      return _questionBody(context, _questionForStep(_step));
    }
    // map post-question steps
    final post =
        _step -
        (_baseBeforeQuestions +
            _questionCount); // 0=sharing,1=health,2=alias,3=finish
    switch (_step) {
      case 0:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: accent(context).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(28),
              ),
              child: const LogoMark(size: 64),
            ),
            const SizedBox(height: 28),
            Text(
              context.tr('welcome_title'),
              style: t.displayMedium?.copyWith(fontSize: 30, height: 1.2),
            ),
            const SizedBox(height: 14),
            Text(
              context.tr('privacy_body'),
              style: t.bodyLarge?.copyWith(height: 1.7),
            ),
            const SizedBox(height: 20),
            SoftCard(
              tint: Tint.lavender,
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  Icon(LucideIcons.sparkles, color: accent(context), size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      context.tr('onb_checkin_subtitle'),
                      style: t.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      case 1:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _stepHeader(
              context,
              context.tr('onb_goals'),
              subtitle: 'Pick a few areas you want support with.',
              icon: LucideIcons.target,
            ),
            const SizedBox(height: 24),
            ChoiceChips(
              options: {for (final g in _goalKeys) g: context.tr('goal_$g')},
              selected: _goals,
              onToggle: (g) => setState(
                () => _goals.contains(g) ? _goals.remove(g) : _goals.add(g),
              ),
            ),
          ],
        );
      case 2:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _stepHeader(
              context,
              context.tr('onb_prefs'),
              subtitle: 'Choose what feels helpful and comfortable.',
              icon: LucideIcons.slidersHorizontal,
            ),
            const SizedBox(height: 24),
            Text('Content you like', style: t.labelLarge),
            const SizedBox(height: 10),
            ChoiceChips(
              options: {
                for (final c in _contentKeys)
                  c: c[0].toUpperCase() + c.substring(1),
              },
              selected: _content,
              onToggle: (c) => setState(
                () =>
                    _content.contains(c) ? _content.remove(c) : _content.add(c),
              ),
            ),
            const SizedBox(height: 20),
            Text(context.tr('language'), style: t.labelLarge),
            const SizedBox(height: 10),
            ChoiceChips(
              options: const {'en': 'English', 'hi': '?????', 'kn': '?????'},
              selected: _contentLangs,
              onToggle: (c) => setState(
                () => _contentLangs.contains(c)
                    ? _contentLangs.remove(c)
                    : _contentLangs.add(c),
              ),
            ),
            const SizedBox(height: 20),
            Text('Chat language', style: t.labelLarge),
            const SizedBox(height: 10),
            ChoiceChips(
              options: const {
                'auto': 'Auto',
                'en': 'English',
                'hi': '?????',
                'kn': '?????',
              },
              selected: {_chatLang},
              onToggle: (c) => setState(() => _chatLang = c),
            ),
            const SizedBox(height: 20),
            SoftCard(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: accent(context).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      LucideIcons.bellRing,
                      color: accent(context),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      context.tr('onb_notif_why'),
                      style: t.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: SecondaryButton(
                    label: _reminder.format(context),
                    onPressed: () async {
                      final p = await showTimePicker(
                        context: context,
                        initialTime: _reminder,
                      );
                      if (p != null) setState(() => _reminder = p);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SecondaryButton(
                    label: context.tr('onb_allow_notifications'),
                    onPressed: () => ref
                        .read(notificationServiceProvider)
                        .requestPermission(),
                  ),
                ),
              ],
            ),
          ],
        );
      case 3:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _stepHeader(
              context,
              context.tr('onb_studies'),
              subtitle: 'Optional details to help us understand your context.',
              icon: LucideIcons.graduationCap,
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _course,
              decoration: InputDecoration(
                labelText: context.tr('course'),
                prefixIcon: const Icon(LucideIcons.bookOpen),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _year,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: context.tr('study_year'),
                prefixIcon: const Icon(LucideIcons.calendar),
              ),
            ),
            const SizedBox(height: 18),
            Text(context.tr('residence'), style: t.labelLarge),
            const SizedBox(height: 10),
            ChoiceChips(
              options: {
                'hostel': context.tr('residence_hostel'),
                'home': context.tr('residence_home'),
                'other': context.tr('residence_other'),
              },
              selected: _residence.text.isEmpty ? {} : {_residence.text},
              onToggle: (value) => setState(() {
                _residence.text = _residence.text == value ? '' : value;
                _error = null;
              }),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: t.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
          ],
        );
      case 4:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _stepHeader(
              context,
              context.tr('onb_activity_goals'),
              subtitle: 'Set gentle daily goals. You can change these later.',
              icon: LucideIcons.activity,
            ),
            const SizedBox(height: 24),
            SoftCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        LucideIcons.footprints,
                        color: accent(context),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${context.tr('steps_today')}: $_stepGoal',
                        style: t.labelLarge,
                      ),
                    ],
                  ),
                  Slider(
                    value: _stepGoal.toDouble(),
                    min: 2000,
                    max: 20000,
                    divisions: 36,
                    onChanged: (v) =>
                        setState(() => _stepGoal = (v / 500).round() * 500),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        LucideIcons.moonStar,
                        color: accent(context),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${context.tr('sleep_last_night')}: ${_sleepGoal.toStringAsFixed(1)} h',
                        style: t.labelLarge,
                      ),
                    ],
                  ),
                  Slider(
                    value: _sleepGoal,
                    min: 5,
                    max: 10,
                    divisions: 10,
                    onChanged: (v) => setState(() => _sleepGoal = v),
                  ),
                ],
              ),
            ),
          ],
        );
      default:
        break;
    }

    if (post == 0) {
      // sharing
      final adult = _isAdult;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _stepHeader(
            context,
            context.tr('sharing_counsellor'),
            subtitle: context.tr('sharing_off_default'),
            icon: LucideIcons.shieldCheck,
          ),
          const SizedBox(height: 20),
          for (final k in counsellorScopes) _scopeTile(context, k),
          if (adult) ...[
            const SizedBox(height: 16),
            for (final k in parentScopes) _scopeTile(context, k),
          ] else ...[
            const SizedBox(height: 16),
            SoftCard(
              tint: Tint.lavender,
              child: Text(
                context.tr('privacy_minor_guardian'),
                style: t.bodyLarge,
              ),
            ),
          ],
        ],
      );
    }
    if (post == 1) {
      // health
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _stepHeader(
            context,
            context.tr('connect_health'),
            subtitle: context.tr('health_rationale'),
            icon: LucideIcons.heartPulse,
          ),
          const SizedBox(height: 20),
          if (_healthConnected)
            SoftCard(
              tint: Tint.sage,
              child: Row(
                children: [
                  Icon(LucideIcons.circleCheck, color: accent(context)),
                  const SizedBox(width: 12),
                  Text(context.tr('onb_connected'), style: t.labelLarge),
                ],
              ),
            )
          else ...[
            if (_healthNeedsInstall) ...[
              PrimaryButton(
                label: context.tr('install_health'),
                onPressed: _healthBusy ? null : _installHealthConnect,
              ),
              const SizedBox(height: 10),
            ],
            SecondaryButton(
              label: context.tr('connect_health'),
              onPressed: _healthBusy ? null : _connectHealth,
            ),
            if (_healthBusy) ...[
              const SizedBox(height: 14),
              const LinearProgressIndicator(),
            ],
            if (_healthError != null) ...[
              const SizedBox(height: 10),
              Text(
                _healthError!,
                style: t.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ],
        ],
      );
    }
    if (post == 2) {
      // alias
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _stepHeader(
            context,
            context.tr('onb_alias'),
            subtitle: context.tr('onb_alias_why'),
            icon: LucideIcons.userRound,
          ),
          const SizedBox(height: 24),
          SoftCard(
            tint: Tint.lavender,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            child: Center(
              child: Text(
                _alias.isEmpty ? '?' : _alias,
                style: t.displayMedium?.copyWith(fontSize: 28),
              ),
            ),
          ),
          const SizedBox(height: 16),
          SecondaryButton(
            label: context.tr('pick_another'),
            onPressed: () async {
              try {
                final a = await ref.read(reposProvider).regenerateAlias();
                if (mounted && a.isNotEmpty) setState(() => _alias = a);
              } catch (e) {
                if (mounted) showSnack(context, failureMessage(context, e));
              }
            },
          ),
        ],
      );
    }
    // finish
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: accent(context).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Icon(LucideIcons.sparkles, color: accent(context), size: 30),
        ),
        const SizedBox(height: 22),
        Text(
          context.tr('onb_finish'),
          style: t.displayMedium?.copyWith(fontSize: 30),
        ),
        const SizedBox(height: 12),
        Text(
          context.tr('showed_up'),
          style: t.bodyLarge?.copyWith(height: 1.7),
        ),
        const SizedBox(height: 18),
        SoftCard(
          tint: Tint.sage,
          child: Row(
            children: [
              Icon(LucideIcons.badgeCheck, color: accent(context)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(context.tr('onb_recs_ready'), style: t.bodyLarge),
              ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              _error!,
              style: t.bodyLarge?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }

  Widget _scopeTile(BuildContext context, String k) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: ink(context).withValues(alpha: 0.08)),
    ),
    child: SwitchListTile.adaptive(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(
        context.tr('scope_$k'),
        style: Theme.of(context).textTheme.labelLarge,
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          context.tr('scope_${k}_eg'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      value: _scopes[k] ?? false,
      onChanged: (v) => setState(() => _scopes[k] = v),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final last = _step == _steps - 1;
    final busy = _busy || _generatingRecs;
    return AppScaffold(
      title: context.tr('app_name'),
      actions: [
        TextButton(
          onPressed: busy
              ? null
              : () => ref.read(sessionProvider.notifier).signOut(),
          child: Text(context.tr('log_out')),
        ),
      ],
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_generatingRecs)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      context.tr('onb_generating_recs'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              if (_step > 0)
                Expanded(
                  child: SecondaryButton(
                    label: context.tr('back'),
                    onPressed: busy ? null : () => _go(-1),
                  ),
                ),
              if (_step > 0) const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: PrimaryButton(
                  label: last ? context.tr('done') : context.tr('next'),
                  loading: busy,
                  onPressed: busy ? null : (last ? _finish : _next),
                ),
              ),
            ],
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: MindProgressBar(value: (_step + 1) / _steps)),
              const SizedBox(width: 12),
              Text(
                '${_step + 1}/$_steps',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 28),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: KeyedSubtree(
              key: ValueKey(_step),
              child: _stepBody(context),
            ),
          ),
        ],
      ),
    );
  }
}

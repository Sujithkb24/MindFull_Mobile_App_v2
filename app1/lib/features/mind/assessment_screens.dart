import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/network/failures.dart';
import '../../core/providers.dart';
import '../../core/support/support_ui.dart';
import '../../core/ui/components.dart';
import '../../core/ui/failure_message.dart';
import '../../core/ui/tokens.dart';

final _instrumentsProvider = FutureProvider.autoDispose<List<dynamic>>(
  (ref) => ref
      .read(reposProvider)
      .instruments(ref.watch(localeProvider).languageCode),
);

final _latestProvider = FutureProvider.autoDispose<Map<String, dynamic>>((
  ref,
) async {
  try {
    return await ref.read(reposProvider).latestAssessments();
  } catch (_) {
    return {};
  }
});

String _bandLabel(dynamic band) {
  if (band is Map) return (band['label'] ?? band['key'] ?? '').toString();
  return (band ?? '').toString();
}

class AssessmentListScreen extends ConsumerWidget {
  const AssessmentListScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(_instrumentsProvider);
    final latest = ref.watch(_latestProvider).asData?.value ?? const {};
    return AppScaffold(
      title: context.tr('assessments'),
      showBack: true,
      child: list.when(
        loading: () => const Padding(
          padding: EdgeInsets.only(top: 32),
          child: LinearProgressIndicator(),
        ),
        error: (e, _) =>
            ErrorState(onRetry: () => ref.invalidate(_instrumentsProvider)),
        data: (items) => Column(
          children: [
            const SizedBox(height: 8),
            for (final i in items.whereType<Map>()) ...[
              Builder(
                builder: (_) {
                  final id = (i['id'] ?? i['instrumentId']).toString();
                  final last = latest[id] is Map
                      ? Map<String, dynamic>.from(latest[id] as Map)
                      : null;
                  final mins = i['estimatedMinutes'] ?? i['minutes'];
                  return SoftCard(
                    tint: Tint.lavender,
                    onTap: () => context.push('/s/mind/assessments/$id'),
                    child: Row(
                      children: [
                        const IconHolder(LucideIcons.clipboardCheck),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (i['name'] ?? id).toString(),
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              if (mins != null)
                                Text(
                                  '~$mins min',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              if (last != null)
                                Text(
                                  '${context.tr('last_result')}: ${_bandLabel(last['band'])}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                        const Icon(LucideIcons.chevronRight),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}

class QuestionnaireScreen extends ConsumerStatefulWidget {
  const QuestionnaireScreen({super.key, required this.instrumentId});
  final String instrumentId;
  @override
  ConsumerState<QuestionnaireScreen> createState() =>
      _QuestionnaireScreenState();
}

class _QuestionnaireScreenState extends ConsumerState<QuestionnaireScreen> {
  final _page = PageController();
  Map<String, dynamic>? _inst;
  Map<String, dynamic> _answers = {};
  String? _key;
  int _index = 0;
  bool _loading = true, _submitting = false;
  String? _error;
  bool _savedOffline = false;

  List<Map<String, dynamic>> get _questions =>
      (_inst?['questions'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

  List<Map<String, dynamic>> get _scale =>
      ((_inst?['responseScale'] ?? _inst?['options']) as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repos = ref.read(reposProvider);
      final inst = await repos.instrument(
        widget.instrumentId,
        ref.read(localeProvider).languageCode,
      );
      final draft = await repos.loadDraft(widget.instrumentId);
      if (!mounted) return;
      setState(() {
        _inst = inst;
        if (draft != null) {
          _answers = Map<String, dynamic>.from(draft['answers'] as Map);
          _key = draft['idempotencyKey'] as String?;
          // resume at the first unanswered question
          final qs = _questions;
          final first = qs.indexWhere(
            (q) => !_answers.containsKey(q['id'].toString()),
          );
          _index = first < 0 ? qs.length - 1 : first;
        }
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_page.hasClients) _page.jumpToPage(_index);
      });
    } catch (e) {
      if (mounted) setState(() => _error = failureMessage(context, e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _answer(String qid, dynamic value) async {
    setState(() => _answers[qid] = value);
    // Every tap saves the draft so leaving and returning resumes in place.
    _key = await ref
        .read(reposProvider)
        .saveDraft(
          widget.instrumentId,
          _inst?['version']?.toString(),
          ref.read(localeProvider).languageCode,
          _answers,
          idempotencyKey: _key,
        );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    if (_index < _questions.length - 1) {
      setState(() => _index++);
      _page.nextPage(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
      _savedOffline = false;
    });
    try {
      final res = await ref
          .read(reposProvider)
          .submitAssessment(
            instrumentId: widget.instrumentId,
            answers: _answers,
            idempotencyKey: _key!,
          );
      await ref.read(reposProvider).clearDraft(widget.instrumentId);
      if (!mounted) return;
      final prompt = SupportPrompt.fromJson(res['supportPrompt']);
      if (prompt != null && prompt.show) {
        await showSupportSheet(context, prompt); // before the result
      }
      if (mounted)
        context.pushReplacement(
          '/s/mind/assessments/${widget.instrumentId}/result',
          extra: res,
        );
    } on NetworkFailure {
      if (mounted) setState(() => _savedOffline = true);
    } catch (e) {
      if (mounted) setState(() => _error = failureMessage(context, e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final qs = _questions;
    final allAnswered =
        qs.isNotEmpty &&
        qs.every((q) => _answers.containsKey(q['id'].toString()));
    return AppScaffold(
      title: (_inst?['name'] ?? context.tr('assessments')).toString(),
      showBack: true,
      scroll: false,
      bottom: allAnswered
          ? PrimaryButton(
              label: context.tr('submit'),
              loading: _submitting,
              onPressed: _submit,
            )
          : null,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && qs.isEmpty
          ? ErrorState(message: _error, onRetry: _load)
          : Column(
              children: [
                const SizedBox(height: 8),
                MindProgressBar(
                  value: qs.isEmpty ? 0 : (_answers.length / qs.length),
                ),
                const SizedBox(height: 16),
                if ((_inst?['timeframe'] ?? '').toString().isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _inst!['timeframe'].toString(),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                Expanded(
                  child: PageView.builder(
                    controller: _page,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: qs.length,
                    onPageChanged: (i) => setState(() => _index = i),
                    itemBuilder: (_, i) {
                      final q = qs[i];
                      final qid = q['id'].toString();
                      return SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 16),
                            Text(
                              '${i + 1} / ${qs.length}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              (q['text'] ?? '').toString(),
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 24),
                            for (final o in _scale) ...[
                              OptionCard(
                                label: (o['label'] ?? o['text'] ?? '')
                                    .toString(),
                                selected:
                                    _answers[qid]?.toString() ==
                                    o['value'].toString(),
                                onTap: () => _answer(qid, o['value']),
                              ),
                              const SizedBox(height: 12),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
                if (_savedOffline)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SoftCard(
                      tint: Tint.butter,
                      child: Text(
                        context.tr('saved_offline_result'),
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                  ),
                if (_error != null && qs.isNotEmpty)
                  Text(_error!, style: Theme.of(context).textTheme.bodySmall),
                Row(
                  children: [
                    TextButton(
                      onPressed: _index == 0
                          ? null
                          : () {
                              setState(() => _index--);
                              _page.previousPage(
                                duration: const Duration(milliseconds: 250),
                                curve: Curves.easeOut,
                              );
                            },
                      child: Text(context.tr('back')),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

class AssessmentResultScreen extends StatefulWidget {
  const AssessmentResultScreen({
    super.key,
    required this.instrumentId,
    this.result,
  });
  final String instrumentId;
  final Map<String, dynamic>? result;
  @override
  State<AssessmentResultScreen> createState() => _AssessmentResultScreenState();
}

class _AssessmentResultScreenState extends State<AssessmentResultScreen> {
  bool _details = false;

  @override
  Widget build(BuildContext context) {
    final r = widget.result ?? const <String, dynamic>{};
    final band = _bandLabel(r['band'] ?? r['bandLabel']);
    final interp =
        (r['interpretation'] ??
                (r['band'] is Map
                    ? (r['band'] as Map)['interpretation']
                    : null) ??
                '')
            .toString();
    final disclaimer = (r['disclaimer'] ?? context.tr('result_disclaimer'))
        .toString();
    final trend = (r['trendText'] ?? r['trend'] ?? '').toString();
    return AppScaffold(
      title: context.tr('assessments'),
      showBack: true,
      child: Column(
        children: [
          const SizedBox(height: 32),
          // The peak moment celebrates taking the step, not the score.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Tokens.rCard),
              color: Tokens.surfaceSoft,
            ),
            child: Column(
              children: [
                Text(
                      band,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.displayMedium,
                    )
                    .animate()
                    .fadeIn(duration: 400.ms)
                    .scale(begin: const Offset(0.95, 0.95)),
                const SizedBox(height: 16),
                if (interp.isNotEmpty)
                  Text(
                    interp,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                if (trend.isNotEmpty && trend != 'null') ...[
                  const SizedBox(height: 12),
                  Text(trend, style: Theme.of(context).textTheme.bodyLarge),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            disclaimer,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          // The numeric score stays hidden so students do not fixate on a number.
          TextButton(
            onPressed: () => setState(() => _details = !_details),
            child: Text(context.tr('show_details')),
          ),
          if (_details)
            Text(
              '${r['totalScore'] ?? r['score'] ?? '—'}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          const SizedBox(height: 24),
          PrimaryButton(
            label: context.tr('see_suggestions'),
            onPressed: () => context.go('/s/me/recommendations'),
          ),
          const SizedBox(height: 12),
          SecondaryButton(
            label: context.tr('talk_to_someone'),
            onPressed: () => context.go('/s/me/counselling'),
          ),
          const SizedBox(height: 24),
          Text(
            context.tr('showed_up'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ],
      ),
    );
  }
}

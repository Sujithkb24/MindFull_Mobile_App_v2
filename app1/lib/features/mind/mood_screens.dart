import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/ui/components.dart';
import '../../core/ui/failure_message.dart';
import '../../core/ui/tokens.dart';
import '../recommendations/recommendations_screen.dart';

const moodTags = ['exams', 'sleep', 'friends', 'family', 'health', 'other'];

/// Local mood entries (offline first). Refreshed after every save.
final localMoodsProvider =
    FutureProvider.autoDispose<List<Map<String, Object?>>>(
      (ref) => ref.read(reposProvider).localMoods(days: 30),
    );

final moodStatsProvider = FutureProvider.autoDispose<Map<String, dynamic>>(
  (ref) => ref.read(reposProvider).moodStats(days: 30),
);

/// The check-in as a bottom sheet in the thumb zone.
Future<void> showMoodSheet(BuildContext context, {int? initialMood}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => MoodCheckInSheet(initialMood: initialMood),
    );

class MoodCheckInScreen extends StatelessWidget {
  const MoodCheckInScreen({super.key});
  @override
  Widget build(BuildContext context) => AppScaffold(
    title: context.tr('checkin_prompt'),
    showBack: true,
    padBottomForNav: true,
    child: const MoodCheckInSheet(inline: true),
  );
}

class MoodCheckInSheet extends ConsumerStatefulWidget {
  const MoodCheckInSheet({super.key, this.initialMood, this.inline = false});
  final int? initialMood;
  final bool inline;
  @override
  ConsumerState<MoodCheckInSheet> createState() => _MoodCheckInSheetState();
}

class _MoodCheckInSheetState extends ConsumerState<MoodCheckInSheet> {
  int? _mood;
  int? _energy, _stress; // 1, 3, 5
  final _tags = <String>{};
  final _note = TextEditingController();
  bool _saving = false, _saved = false;

  @override
  void initState() {
    super.initState();
    _mood = widget.initialMood;
  }

  Future<void> _save() async {
    if (_mood == null) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(reposProvider)
          .logMood(
            mood: _mood!,
            energy: _energy,
            stress: _stress,
            tags: _tags.toList(),
            note: _note.text.trim(),
          );
      ref.invalidate(localMoodsProvider);
      ref.invalidate(moodStatsProvider);
      setState(() => _saved = true); // peak moment: bounce + glow
      await Future<void>.delayed(const Duration(milliseconds: 1400));
      if (!mounted) return;
      ref.invalidate(recommendationsProvider);
      if (widget.inline) {
        context.pop();
      } else {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) showSnack(context, failureMessage(context, e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _levels(String label, int? value, ValueChanged<int> on) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 8),
      Row(
        children: [
          for (final e in {
            1: 'level_low',
            3: 'level_medium',
            5: 'level_high',
          }.entries) ...[
            Expanded(
              child: OptionCard(
                label: context.tr(e.value),
                selected: value == e.key,
                onTap: () => on(e.key),
              ),
            ),
            if (e.key != 5) const SizedBox(width: 8),
          ],
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: EdgeInsets.fromLTRB(
        widget.inline ? 0 : 24,
        8,
        widget.inline ? 0 : 24,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: _saved
          ? Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MoodFace(level: _mood!, size: 72, selected: true)
                        .animate()
                        .scale(duration: 300.ms, curve: Curves.easeOutBack),
                    const SizedBox(height: 24),
                    Text(
                      context.tr('mood_saved'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      context.tr('see_you_tomorrow'),
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ],
                ),
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.tr('checkin_prompt'),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 120,
                      child: PrimaryButton(
                        label: context.tr('save'),
                        loading: _saving,
                        onPressed: _mood == null ? null : _save,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  context.tr('save_mood_hint'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var i = 1; i <= 5; i++)
                      InkWell(
                        borderRadius: BorderRadius.circular(32),
                        onTap: () => setState(() => _mood = i),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Column(
                            children: [
                              MoodFace(
                                level: i,
                                size: 48,
                                selected: _mood == i,
                              ),
                              const SizedBox(height: 4),
                              SizedBox(
                                width: 56,
                                child: Text(
                                  context.tr('mood_$i'),
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                _levels(
                  context.tr('energy'),
                  _energy,
                  (v) => setState(() => _energy = v),
                ),
                const SizedBox(height: 16),
                _levels(
                  context.tr('stress'),
                  _stress,
                  (v) => setState(() => _stress = v),
                ),
                const SizedBox(height: 16),
                ChoiceChips(
                  options: {for (final t in moodTags) t: t},
                  selected: _tags,
                  onToggle: (t) => setState(
                    () => _tags.contains(t) ? _tags.remove(t) : _tags.add(t),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _note,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: context.tr('note_hint'),
                  ),
                ),
              ],
            ),
    );
    return widget.inline ? body : SingleChildScrollView(child: body);
  }
}

/// Month heatmap + 30 day line from local data merged with server stats.
class MoodHistory extends ConsumerWidget {
  const MoodHistory({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = ref.watch(localMoodsProvider);
    final stats = ref.watch(moodStatsProvider);
    return local.when(
      loading: () => const LinearProgressIndicator(),
      error: (e, _) =>
          ErrorState(onRetry: () => ref.invalidate(localMoodsProvider)),
      data: (rows) {
        if (rows.isEmpty)
          return EmptyState(
            message: context.tr('empty_first_checkin'),
            actionLabel: context.tr('checkin_prompt'),
            onAction: () => showMoodSheet(context),
          );
        // average per local date
        final byDate = <String, List<int>>{};
        for (final r in rows) {
          byDate
              .putIfAbsent(r['local_date'] as String, () => [])
              .add(r['mood'] as int);
        }
        final low =
            rows.take(3).every((r) => (r['mood'] as int) <= 2) &&
            rows.length >= 3;
        final tagCount = <String, int>{};
        for (final r in rows) {
          final t = r['tags'] as String?;
          if (t == null) continue;
          for (final x in (jsonDecode(t) as List)) {
            tagCount[x.toString()] = (tagCount[x.toString()] ?? 0) + 1;
          }
        }
        final topTags =
            (tagCount.entries.toList()
                  ..sort((a, b) => b.value.compareTo(a.value)))
                .take(3);
        final streak = (stats.asData?.value['streak'] ?? 0);
        final now = DateTime.now();
        String key(DateTime d) =>
            '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (low) // local suggestion only; nothing is sent to the server
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: SoftCard(
                  tint: Tint.support,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('mood_low_streak'),
                        style: Theme.of(context).textTheme.bodyLarge!.copyWith(
                          color: Tint.support.onColor(isDark(context)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SecondaryButton(
                        label: context.tr('game_steady_breath'),
                        icon: LucideIcons.wind,
                        onPressed: () => context.push('/s/play/steady_breath'),
                      ),
                      const SizedBox(height: 8),
                      SecondaryButton(
                        label: context.tr('talk_to_someone'),
                        onPressed: () => context.push('/s/me/counselling'),
                      ),
                    ],
                  ),
                ),
              ),
            Text('ðŸ”¥ $streak', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 12),
            // heatmap: last 30 days
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 29; i >= 0; i--)
                  Builder(
                    builder: (_) {
                      final d = now.subtract(Duration(days: i));
                      final v = byDate[key(d)];
                      final avg = v == null
                          ? null
                          : v.reduce((a, b) => a + b) / v.length;
                      return Semantics(
                        label:
                            '${key(d)} ${avg == null ? '-' : avg.toStringAsFixed(1)}',
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            color: avg == null
                                ? ink(context).withValues(alpha: 0.06)
                                : Color.lerp(
                                    Tint.sky.color(isDark(context)),
                                    accent(context),
                                    (avg - 1) / 4,
                                  ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            avg == null ? '' : avg.toStringAsFixed(0),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
            if (topTags.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: [
                  for (final t in topTags)
                    Chip(label: Text('${t.key} Â· ${t.value}')),
                ],
              ),
            ],
            const SizedBox(height: 16),
            for (final r in rows.take(10))
              Dismissible(
                key: ValueKey(r['local_id']),
                direction: DismissDirection.endToStart,
                background: Container(color: Colors.transparent),
                onDismissed: (_) async {
                  await ref
                      .read(reposProvider)
                      .deleteMood(
                        r['local_id'] as String,
                        serverId: r['server_id'] as String?,
                      );
                  ref.invalidate(localMoodsProvider);
                },
                child: ListTile(
                  leading: MoodFace(level: r['mood'] as int, size: 36),
                  title: Text(context.tr('mood_${r['mood']}')),
                  subtitle: Text(r['local_date'] as String),
                  trailing: (r['synced'] as int) == 0
                      ? const Icon(LucideIcons.cloudOff, size: 16)
                      : null,
                ),
              ),
          ],
        );
      },
    );
  }
}

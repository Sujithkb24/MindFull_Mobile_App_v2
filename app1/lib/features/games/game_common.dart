import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/network/failures.dart';
import '../../core/providers.dart';
import '../../core/ui/components.dart';
import '../../core/ui/tokens.dart';

/// Game catalogue with per-game configuration (cached; defaults when offline).
final gameCatalogueProvider = FutureProvider.autoDispose<Map<String, Map<String, dynamic>>>((ref) async {
  final r = await ref.read(reposProvider).gameCatalogue();
  final out = <String, Map<String, dynamic>>{};
  for (final g in (r['games'] as List? ?? const []).whereType<Map>()) {
    out[(g['gameType'] ?? g['id'] ?? g['type']).toString()] = Map<String, dynamic>.from(g);
  }
  return out;
});

class GameResult {
  GameResult({required this.score, required this.durationSec, required this.metrics, required this.startedAt, this.completed = true});
  final int score, durationSec;
  final Map<String, dynamic> metrics;
  final DateTime startedAt;
  final bool completed;
}

/// Sends the finished session through the outbox. Sessions shorter than the game's
/// minimum duration are not submitted. Returns true when it was queued.
Future<bool> submitGame(WidgetRef ref, String gameType, GameResult r, {int minSeconds = 10}) async {
  if (r.durationSec < minSeconds) return false;
  final ended = DateTime.now().toUtc();
  final started = r.startedAt.toUtc().isBefore(ended) ? r.startedAt.toUtc() : ended.subtract(Duration(seconds: r.durationSec));
  await ref.read(reposProvider).submitGameSession({
    'gameType': gameType,
    'startedAt': started.toIso8601String(),
    'endedAt': ended.toIso8601String(),
    'durationSec': r.durationSec,
    'completed': r.completed,
    'score': r.score,
    'metrics': r.metrics,
    'clientVersion': ref.read(appVersionProvider),
  });
  return true;
}

/// Shared frame: pause, quit confirm, countdown, pause on background. No losing state.
class GameFrame extends StatefulWidget {
  const GameFrame({
    super.key,
    required this.title,
    required this.builder,
    required this.onPauseChanged,
    this.countdown = true,
  });
  final String title;
  final bool countdown;
  final Widget Function(BuildContext, bool paused, bool running) builder;
  final ValueChanged<bool> onPauseChanged;
  @override
  State<GameFrame> createState() => _GameFrameState();
}

class _GameFrameState extends State<GameFrame> with WidgetsBindingObserver {
  bool paused = false;
  int count = 3;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.countdown) {
      _tick();
    } else {
      count = 0;
    }
  }

  Future<void> _tick() async {
    while (count > 0 && mounted) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (mounted) setState(() => count--);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed && !paused) _setPaused(true); // auto pause in background
  }

  void _setPaused(bool v) {
    setState(() => paused = v);
    widget.onPauseChanged(v);
  }

  Future<void> _quit() async {
    _setPaused(true);
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        content: Text('${widget.title}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.tr('resume'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(context.tr('quit'))),
        ],
      ),
    );
    if (yes == true && mounted) {
      context.pop();
    } else {
      _setPaused(false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _quit();
        },
        child: Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: false,
            title: Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
            actions: [
              IconButton(
                tooltip: paused ? context.tr('resume') : context.tr('pause'),
                icon: Icon(paused ? LucideIcons.play : LucideIcons.pause),
                onPressed: count > 0 ? null : () => _setPaused(!paused),
              ),
              IconButton(tooltip: context.tr('quit'), icon: const Icon(LucideIcons.x), onPressed: _quit),
              const SizedBox(width: 8),
            ],
          ),
          body: SafeArea(
            child: Stack(children: [
              widget.builder(context, paused, count == 0),
              if (count > 0)
                Center(child: Text('$count', style: Theme.of(context).textTheme.displayMedium!.copyWith(fontSize: 72))),
              if (paused && count == 0)
                Container(
                  color: Colors.black26,
                  alignment: Alignment.center,
                  child: SizedBox(width: 200, child: PrimaryButton(label: context.tr('resume'), onPressed: () => _setPaused(false))),
                ),
            ]),
          ),
        ),
      );
}

/// Result card shown after a session. No score shaming, no health claims.
class GameResultCard extends StatelessWidget {
  const GameResultCard({super.key, required this.score, required this.queued});
  final int score;
  final bool queued;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SoftCard(
              tint: Tint.sage,
              child: Column(children: [
                Text('$score', style: Theme.of(context).textTheme.displayMedium),
                const SizedBox(height: 8),
                Text(queued ? context.tr('game_saved_offline') : context.tr('showed_up'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
              ]),
            ),
            const SizedBox(height: 24),
            PrimaryButton(label: context.tr('done'), onPressed: () => context.pop()),
          ]),
        ),
      );
}

/// True when the system or the app asks for calm motion.
bool calmMotion(BuildContext c, WidgetRef ref) => reduceMotionOf(c, ref);

/// Online result handling is the same for all games.
Future<bool> finishGame(WidgetRef ref, String type, GameResult r, {int minSeconds = 10}) async {
  try {
    return await submitGame(ref, type, r, minSeconds: minSeconds);
  } on AppFailure {
    return false;
  }
}

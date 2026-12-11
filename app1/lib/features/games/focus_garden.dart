import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/strings.dart';
import '../../core/ui/tokens.dart';
import 'game_common.dart';

/// Focus Garden: plants and weeds appear; tap only the plants. 90 seconds, no fail state.
class FocusGardenScreen extends ConsumerStatefulWidget {
  const FocusGardenScreen({super.key});
  @override
  ConsumerState<FocusGardenScreen> createState() => _FocusGardenScreenState();
}

class _Item {
  _Item(this.pos, this.plant, this.shownAt);
  final Offset pos; // 0..1
  final bool plant;
  final DateTime shownAt;
}

class _FocusGardenScreenState extends ConsumerState<FocusGardenScreen> {
  static const _totalSec = 90;
  final _rnd = Random();
  Timer? _spawn, _clock;
  _Item? _item;
  bool _paused = false, _running = false, _done = false, _queued = false;
  int _elapsed = 0, _rounds = 0, _correct = 0, _reactionSum = 0;
  final DateTime _started = DateTime.now();

  void _start() {
    if (_running) return;
    _running = true;
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_paused) return;
      setState(() => _elapsed++);
      if (_elapsed >= _totalSec) _finish();
    });
    _next();
  }

  void _next() {
    _spawn?.cancel();
    _spawn = Timer(Duration(milliseconds: 600 + _rnd.nextInt(700)), () {
      if (_paused || _done) {
        _next();
        return;
      }
      setState(() {
        _item = _Item(Offset(0.1 + _rnd.nextDouble() * 0.8, 0.1 + _rnd.nextDouble() * 0.8), _rnd.nextDouble() < 0.7, DateTime.now());
        _rounds++;
      });
      // short window; a missed item just disappears
      _spawn = Timer(const Duration(milliseconds: 1400), () {
        if (mounted && !_done) {
          setState(() => _item = null);
          _next();
        }
      });
    });
  }

  void _tap() {
    final i = _item;
    if (i == null || _paused) return;
    if (i.plant) {
      _correct++;
      _reactionSum += DateTime.now().difference(i.shownAt).inMilliseconds;
    }
    setState(() => _item = null); // tapping a weed is simply ignored, no penalty
    _next();
  }

  Future<void> _finish() async {
    if (_done) return;
    _done = true;
    _clock?.cancel();
    _spawn?.cancel();
    final queued = await finishGame(
        ref,
        'focus_garden',
        GameResult(
          score: _correct * 10,
          durationSec: _elapsed,
          startedAt: _started,
          metrics: {
            'rounds': _rounds,
            'correct': _correct,
            'avgReactionMs': _correct == 0 ? 0 : _reactionSum ~/ _correct,
            'plantStage': (_correct ~/ 5).clamp(0, 5),
          },
        ),
        minSeconds: 30);
    if (mounted) setState(() => _queued = queued);
  }

  @override
  void dispose() {
    _spawn?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GameFrame(
        title: context.tr('game_focus_garden'),
        onPauseChanged: (p) => _paused = p,
        builder: (context, paused, running) {
          if (running) WidgetsBinding.instance.addPostFrameCallback((_) => _start());
          if (_done) return GameResultCard(score: _correct * 10, queued: _queued);
          final stage = (_correct ~/ 5).clamp(0, 5);
          return Column(children: [
            Padding(padding: const EdgeInsets.all(24), child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: _elapsed / _totalSec, minHeight: 8))),
            Expanded(
              child: LayoutBuilder(builder: (_, box) {
                final i = _item;
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 24),
                  decoration: BoxDecoration(color: Tint.sage.color(isDark(context)), borderRadius: BorderRadius.circular(Tokens.rCard)),
                  child: Stack(children: [
                    Align(alignment: Alignment.bottomCenter, child: Padding(padding: const EdgeInsets.all(16), child: Row(mainAxisSize: MainAxisSize.min, children: [for (var k = 0; k <= stage; k++) const Icon(LucideIcons.sprout, size: 28)]))),
                    if (i != null)
                      Positioned(
                        left: i.pos.dx * (box.maxWidth - 48) - 28,
                        top: i.pos.dy * box.maxHeight - 28,
                        child: Semantics(
                          button: true,
                          label: i.plant ? 'plant' : 'weed',
                          child: GestureDetector(
                            onTap: _tap,
                            child: Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: i.plant ? accent(context).withValues(alpha: 0.2) : ink(context).withValues(alpha: 0.08)),
                              child: Icon(i.plant ? LucideIcons.flower : LucideIcons.leaf, size: 32, color: i.plant ? accent(context) : ink(context).withValues(alpha: 0.5)),
                            ),
                          ),
                        ),
                      ),
                  ]),
                );
              }),
            ),
            const SizedBox(height: 24),
          ]);
        },
      );
}

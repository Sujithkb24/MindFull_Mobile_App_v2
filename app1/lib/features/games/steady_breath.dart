import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/strings.dart';
import '../../core/ui/tokens.dart';
import 'game_common.dart';

/// Steady Breath: circle grows (in), holds, shrinks (out). Works fully offline.
/// With submit=false (Get help) nothing is uploaded.
class SteadyBreathScreen extends ConsumerStatefulWidget {
  const SteadyBreathScreen({super.key, this.submit = true});
  final bool submit;
  @override
  ConsumerState<SteadyBreathScreen> createState() => _SteadyBreathScreenState();
}

class _SteadyBreathScreenState extends ConsumerState<SteadyBreathScreen>
    with SingleTickerProviderStateMixin {
  // Default 4-4-6 pattern and 6 cycles; the catalogue can override both.
  List<int> _pattern = [4, 4, 6];
  int _target = 6;
  int _cycle = 0;
  int _phase = 0; // 0 in, 1 hold, 2 out
  bool _paused = false, _running = false, _done = false, _queued = false;
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
    value: 0,
  );
  Timer? _timer;
  final DateTime _started = DateTime.now();
  int _remaining = 4;

  @override
  void initState() {
    super.initState();
    ref
        .read(gameCatalogueProvider.future)
        .then((m) {
          final cfg = m['steady_breath'];
          final p = (cfg?['pattern'] ?? cfg?['config']?['pattern']) as List?;
          if (p != null && p.length == 3)
            _pattern = p.map((e) => (e as num).toInt()).toList();
          final t = cfg?['cyclesTarget'] ?? cfg?['config']?['cyclesTarget'];
          if (t is num) _target = t.toInt();
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _begin() {
    if (_running) return;
    _running = true;
    _startPhase(0);
  }

  void _startPhase(int p) {
    _phase = p;
    _remaining = _pattern[p];
    HapticFeedback.selectionClick(); // soft tap at each phase
    final reduce = calmMotion(context, ref);
    _c.duration = Duration(seconds: _pattern[p]);
    if (!reduce) {
      if (p == 0) _c.forward(from: 0);
      if (p == 2) _c.reverse(from: 1);
    }
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_paused) return;
      setState(() => _remaining--);
      if (_remaining <= 0) {
        t.cancel();
        if (p == 2) {
          _cycle++;
          if (_cycle >= _target) {
            _finish();
            return;
          }
          _startPhase(0);
        } else {
          _startPhase(p + 1);
        }
      }
    });
    setState(() {});
  }

  Future<void> _finish() async {
    final secs = DateTime.now().difference(_started).inSeconds;
    var queued = false;
    if (widget.submit) {
      queued = await finishGame(
        ref,
        'steady_breath',
        GameResult(
          score: _cycle * 10,
          durationSec: secs,
          startedAt: _started,
          metrics: {
            'pattern': _pattern.join('-'),
            'cyclesCompleted': _cycle,
            'cyclesTarget': _target,
          },
        ),
      );
    }
    if (mounted)
      setState(() {
        _done = true;
        _queued = queued;
      });
  }

  String _cue(BuildContext c) =>
      [c.tr('breathe_in'), c.tr('breathe_hold'), c.tr('breathe_out')][_phase];

  @override
  Widget build(BuildContext context) {
    final reduce = calmMotion(context, ref);
    return GameFrame(
      title: context.tr('game_steady_breath'),
      onPauseChanged: (p) {
        _paused = p;
        if (p) {
          _c.stop();
        } else if (_phase == 0) {
          _c.forward();
        } else if (_phase == 2) {
          _c.reverse();
        }
      },
      builder: (context, paused, running) {
        if (running)
          WidgetsBinding.instance.addPostFrameCallback((_) => _begin());
        if (_done)
          return widget.submit
              ? GameResultCard(score: _cycle * 10, queued: _queued)
              : _doneSimple(context);
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: _c,
                builder: (_, __) {
                  final size = reduce
                      ? 200.0
                      : 120 + 120 * Curves.easeInOut.transform(_c.value);
                  return Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Tint.lavender.color(isDark(context)),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$_remaining',
                      style: Theme.of(context).textTheme.displayMedium,
                    ),
                  );
                },
              ),
              const SizedBox(height: 32),
              Text(
                running ? _cue(context) : '',
                style: Theme.of(context).textTheme.displayMedium,
              ),
              const SizedBox(height: 16),
              if (reduce)
                SizedBox(
                  width: 200,
                  child: LinearProgressIndicator(value: _cycle / _target),
                ),
              Text(
                '${_cycle.clamp(0, _target)} / $_target',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _doneSimple(BuildContext context) => Center(
    child: Text(
      context.tr('showed_up'),
      style: Theme.of(context).textTheme.titleLarge,
      textAlign: TextAlign.center,
    ),
  );
}

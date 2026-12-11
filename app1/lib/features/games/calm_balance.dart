import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../core/l10n/strings.dart';
import '../../core/ui/tokens.dart';
import 'game_common.dart';

/// Calm Balance: tilt the phone to keep a ball inside a slowly drifting ring.
/// Falls back to finger dragging when there is no accelerometer.
class CalmBalanceScreen extends ConsumerStatefulWidget {
  const CalmBalanceScreen({super.key});
  @override
  ConsumerState<CalmBalanceScreen> createState() => _CalmBalanceScreenState();
}

class _CalmBalanceScreenState extends ConsumerState<CalmBalanceScreen>
    with SingleTickerProviderStateMixin {
  static const _totalMs = 120000;
  static const _ringRadius = 0.22; // in normalised units (-1..1)

  late final Ticker _ticker;
  StreamSubscription<AccelerometerEvent>? _sub;
  final _repaint = ValueNotifier<int>(0);
  double _fx = 0, _fy = 0; // low-pass filtered accelerometer
  Offset _ball = Offset.zero, _target = Offset.zero, _drag = Offset.zero;
  bool _hasSensor = false,
      _paused = false,
      _running = false,
      _done = false,
      _queued = false;
  Duration _last = Duration.zero;
  double _t = 0, _devSum = 0;
  int _frames = 0, _inTargetMs = 0, _elapsedMs = 0, _held = 0;
  bool _inside = false;
  final DateTime _started = DateTime.now();

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    _sub = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval)
        .listen((e) {
          _hasSensor = true;
          const a = 0.1; // low-pass filter
          _fx += a * (e.x - _fx);
          _fy += a * (e.y - _fy);
        }, onError: (_) => _hasSensor = false);
  }

  void _start() {
    if (_running) return;
    _running = true;
    _ticker.start();
  }

  void _tick(Duration now) {
    final dt = now - _last;
    _last = now;
    if (_paused || _done) return;
    final ms = dt.inMilliseconds.clamp(0, 50);
    _t += ms / 1000;
    _elapsedMs += ms;
    _target = Offset(sin(_t * 0.3) * 0.5, cos(_t * 0.21) * 0.5); // slow drift
    final goal = _hasSensor ? Offset(-_fx / 9.8, _fy / 9.8) : _drag;
    _ball = Offset(
      _ball.dx + (goal.dx - _ball.dx) * 0.15,
      _ball.dy + (goal.dy - _ball.dy) * 0.15,
    );
    final d = (_ball - _target).distance;
    _devSum += d;
    _frames++;
    final inside = d < _ringRadius;
    if (inside) _inTargetMs += ms;
    if (inside && !_inside) _held++;
    _inside = inside;
    _repaint.value++;
    if (_elapsedMs >= _totalMs) _finish();
  }

  Future<void> _finish() async {
    _done = true;
    _ticker.stop();
    final score = (_inTargetMs / 1000).round();
    final queued = await finishGame(
      ref,
      'calm_balance',
      GameResult(
        score: score,
        durationSec: (_elapsedMs / 1000).round(),
        startedAt: _started,
        metrics: {
          'timeInTargetMs': _inTargetMs,
          'avgDeviation': _frames == 0 ? 0 : _devSum / _frames,
          'targetsHeld': _held,
          'difficulty': 1,
        },
      ),
      minSeconds: 30,
    );
    if (mounted) setState(() => _queued = queued);
  }

  @override
  void dispose() {
    _sub?.cancel(); // sensor subscriptions are cancelled in dispose
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = calmMotion(context, ref);
    return GameFrame(
      title: context.tr('game_calm_balance'),
      onPauseChanged: (p) => _paused = p,
      builder: (context, paused, running) {
        if (running)
          WidgetsBinding.instance.addPostFrameCallback((_) => _start());
        if (_done)
          return GameResultCard(
            score: (_inTargetMs / 1000).round(),
            queued: _queued,
          );
        return LayoutBuilder(
          builder: (context, box) {
            final side = min(box.maxWidth, box.maxHeight);
            return GestureDetector(
              onPanUpdate: (d) {
                if (_hasSensor) return;
                _drag = Offset(
                  (_drag.dx + d.delta.dx / (side / 2)).clamp(-1, 1),
                  (_drag.dy + d.delta.dy / (side / 2)).clamp(-1, 1),
                );
              },
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: MindProgressBarShim(value: _elapsedMs / _totalMs),
                  ),
                  Expanded(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _BalancePainter(
                        this,
                        accent(context),
                        Tint.lavender.color(isDark(context)),
                        reduce,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class MindProgressBarShim extends StatelessWidget {
  const MindProgressBarShim({super.key, required this.value});
  final double value;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(4),
    child: LinearProgressIndicator(value: value.clamp(0, 1), minHeight: 8),
  );
}

class _BalancePainter extends CustomPainter {
  _BalancePainter(this.s, this.fg, this.ringColor, this.calm)
    : super(repaint: s._repaint);
  final _CalmBalanceScreenState s;
  final Color fg, ringColor;
  final bool calm;
  @override
  void paint(Canvas c, Size size) {
    final r = min(size.width, size.height) / 2;
    final centre = size.center(Offset.zero);
    Offset map(Offset o) => centre + o * r;
    final ring = map(s._target);
    c.drawCircle(
      ring,
      _CalmBalanceScreenState._ringRadius * r,
      Paint()..color = ringColor,
    );
    c.drawCircle(
      ring,
      _CalmBalanceScreenState._ringRadius * r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = fg.withValues(alpha: 0.4),
    );
    c.drawCircle(map(s._ball), 16, Paint()..color = fg);
  }

  @override
  bool shouldRepaint(_BalancePainter o) => false; // driven by the repaint notifier
}

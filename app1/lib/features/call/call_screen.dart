import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/providers.dart';
import '../../core/ui/components.dart';
import '../../core/ui/failure_message.dart';
import '../../core/ui/tokens.dart';

/// Firestore signalling. Security rules allow a signal document only with exactly
/// the keys from, to, type, payload, createdAt and expiresAt.
class SignalingClient {
  SignalingClient(this.roomId, this.myUid, this.peerUid);
  final String roomId, myUid, peerUid;

  CollectionReference<Map<String, dynamic>> get _signals => FirebaseFirestore
      .instance
      .collection('call_rooms')
      .doc(roomId)
      .collection('signals');

  // Needs a composite index on (to, createdAt) in firestore.indexes.json
  Stream<Map<String, dynamic>> incoming() => _signals
      .where('to', isEqualTo: myUid)
      .orderBy('createdAt')
      .snapshots()
      .expand(
        (s) => s.docChanges.where((c) => c.type == DocumentChangeType.added),
      )
      .map((c) => c.doc.data()!);

  Future<void> send(String type, Map<String, dynamic> payload) => _signals.add({
    'from': myUid,
    'to': peerUid,
    'type': type,
    'payload': payload,
    'createdAt': FieldValue.serverTimestamp(),
    'expiresAt': Timestamp.fromDate(
      DateTime.now().add(const Duration(hours: 24)),
    ),
  });
}

class CallScreen extends ConsumerStatefulWidget {
  const CallScreen({super.key, required this.roomId});
  final String roomId;
  @override
  ConsumerState<CallScreen> createState() => _CallScreenState();
}

enum _Stage { prejoin, joining, inCall, ended, closed }

class _CallScreenState extends ConsumerState<CallScreen> {
  static const _secure = MethodChannel('mindfull/secure');

  final _localR = RTCVideoRenderer(), _remoteR = RTCVideoRenderer();
  RTCPeerConnection? _pc;
  MediaStream? _local;
  SignalingClient? _signaling;
  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _waitTimer, _statsTimer;
  final _queued = <RTCIceCandidate>[];
  bool _remoteSet = false;

  _Stage _stage = _Stage.prejoin;
  bool _videoOn = false,
      _muted = false,
      _speaker = true,
      _remoteJoined = false,
      _poor = false;
  String? _error;
  late final bool _hideAfter;

  @override
  void initState() {
    super.initState();
    _hideAfter = ref.read(hideInRecentsProvider); // restored when the call ends
    _localR.initialize();
    _remoteR.initialize();
    WakelockPlus.enable();
    _secure.invokeMethod('setSecure', _hideAfter).catchError((_) {});
    _preview();
  }

  Future<void> _preview() async {
    // Video starts off (audio only) until the student has chosen to reveal their identity.
    final cam = await Permission.camera.request();
    final mic = await Permission.microphone.request();
    if (!mic.isGranted) {
      if (mounted) setState(() => _error = context.tr('call_permission'));
      return;
    }
    try {
      _local = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': false,
      });
      _localR.srcObject = _local;
      if (mounted) setState(() => _videoOn = false);
    } catch (_) {
      if (mounted) setState(() => _error = context.tr('call_permission'));
    }
    if (!cam.isGranted && mounted) setState(() {});
  }

  Future<void> _toggleVideo() async {
    if (_videoOn) {
      for (final t in _local?.getVideoTracks() ?? <MediaStreamTrack>[]) {
        t.enabled = false;
      }
      setState(() => _videoOn = false);
      return;
    }
    if (!(await Permission.camera.request()).isGranted) return;
    final tracks = _local?.getVideoTracks() ?? <MediaStreamTrack>[];
    if (tracks.isEmpty) {
      final s = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {'facingMode': 'user'},
      });
      final track = s.getVideoTracks().first;
      _local?.addTrack(track);
      await _pc?.addTrack(track, _local!);
      _localR.srcObject = _local;
    } else {
      for (final t in tracks) {
        t.enabled = true;
      }
    }
    setState(() => _videoOn = true);
  }

  Future<void> _join() async {
    setState(() {
      _stage = _Stage.joining;
      _error = null;
    });
    final repos = ref.read(reposProvider);
    try {
      final room = await repos.joinRoom(widget.roomId);
      final myUid = FirebaseAuth.instance.currentUser!.uid;
      final peer =
          (room['peerId'] ??
                  room['peerUid'] ??
                  room['counsellorUid'] ??
                  room['counsellorId'] ??
                  '')
              .toString();
      if (peer.isEmpty) throw StateError('no peer');
      _signaling = SignalingClient(widget.roomId, myUid, peer);
      // 3. Listen first so an offer written earlier is not missed (Firestore replays it).
      _sub = _signaling!.incoming().listen(_onSignal);
      final ice = await repos.iceServers(widget.roomId);
      _pc = await createPeerConnection({
        'iceServers': (ice['iceServers'] ?? ice['servers'] ?? const []),
        'sdpSemantics': 'unified-plan',
      });
      for (final t in _local?.getTracks() ?? <MediaStreamTrack>[]) {
        await _pc!.addTrack(t, _local!);
      }
      _pc!.onIceCandidate = (c) => _signaling?.send('ice', {
        'candidate': c.candidate,
        'sdpMid': c.sdpMid,
        'sdpMLineIndex': c.sdpMLineIndex,
      });
      _pc!.onTrack = (e) {
        if (e.streams.isNotEmpty) {
          _remoteR.srcObject = e.streams.first;
          if (mounted) setState(() => _remoteJoined = true);
        }
      };
      if (!mounted) return;
      setState(() => _stage = _Stage.inCall);
      // after 15 minutes without the counsellor the room is closed
      _waitTimer = Timer(const Duration(minutes: 15), () {
        if (!_remoteJoined && mounted) {
          _teardown();
          setState(() => _stage = _Stage.closed);
        }
      });
      _statsTimer = Timer.periodic(
        const Duration(seconds: 10),
        (_) => _checkQuality(),
      );
    } catch (e) {
      if (mounted)
        setState(() {
          _stage = _Stage.prejoin;
          _error = failureMessage(context, e);
        });
    }
  }

  Future<void> _onSignal(Map<String, dynamic> s) async {
    final p = Map<String, dynamic>.from(s['payload'] as Map);
    final pc = _pc;
    if (pc == null) return;
    switch (s['type']) {
      case 'offer': // also handles repeated offers (ICE restart) on the same connection
        await pc.setRemoteDescription(
          RTCSessionDescription(p['sdp'], p['type']),
        );
        _remoteSet = true;
        for (final c in _queued) {
          await pc.addCandidate(c);
        }
        _queued.clear();
        final answer = await pc.createAnswer();
        await pc.setLocalDescription(answer);
        await _signaling!.send('answer', {
          'sdp': answer.sdp,
          'type': answer.type,
        });
      case 'ice':
        final c = RTCIceCandidate(
          p['candidate'],
          p['sdpMid'],
          p['sdpMLineIndex'],
        );
        if (_remoteSet) {
          await pc.addCandidate(c);
        } else {
          _queued.add(c); // arrived before the remote description
        }
      case 'bye':
        await _endLocally();
    }
  }

  Future<void> _checkQuality() async {
    final pc = _pc;
    if (pc == null) return;
    try {
      final stats = await pc.getStats();
      var lost = 0, recv = 0;
      for (final r in stats) {
        if (r.type == 'inbound-rtp') {
          lost += (r.values['packetsLost'] as num?)?.toInt() ?? 0;
          recv += (r.values['packetsReceived'] as num?)?.toInt() ?? 0;
        }
      }
      final poor = recv > 50 && lost / (lost + recv) > 0.1;
      if (poor != _poor && mounted) setState(() => _poor = poor);
    } catch (_) {}
  }

  Future<void> _end() async {
    try {
      await _signaling?.send('bye', {});
    } catch (_) {}
    try {
      await ref.read(reposProvider).endRoom(widget.roomId);
    } catch (_) {}
    await _endLocally();
  }

  Future<void> _endLocally() async {
    await _teardown();
    if (mounted) {
      setState(() => _stage = _Stage.ended);
      context.pop();
    }
  }

  Future<void> _teardown() async {
    _waitTimer?.cancel();
    _statsTimer?.cancel();
    await _sub?.cancel();
    _sub = null;
    await _pc?.close();
    _pc = null;
    for (final t in _local?.getTracks() ?? <MediaStreamTrack>[]) {
      await t.stop(); // release camera and microphone; nothing is recorded
    }
    await _local?.dispose();
    _local = null;
  }

  @override
  void dispose() {
    _teardown();
    _localR.dispose();
    _remoteR.dispose();
    WakelockPlus.disable();
    _secure.invokeMethod('setSecure', _hideAfter).catchError((_) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    if (_stage == _Stage.closed) {
      return AppScaffold(
        title: context.tr('counselling'),
        showBack: true,
        child: Padding(
          padding: const EdgeInsets.only(top: 48),
          child: Text(context.tr('call_closed'), style: t.bodyLarge),
        ),
      );
    }
    if (_stage == _Stage.prejoin || _stage == _Stage.joining) {
      return AppScaffold(
        title: context.tr('join_session'),
        showBack: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 16),
            AspectRatio(
              aspectRatio: 3 / 4,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Tokens.rCard),
                child: _videoOn
                    ? RTCVideoView(
                        _localR,
                        mirror: true,
                        objectFit:
                            RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                      )
                    : Container(
                        color: Tint.lavender.color(isDark(context)),
                        child: const Center(
                          child: Icon(LucideIcons.videoOff, size: 48),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(context.tr('call_video')),
              value: _videoOn,
              onChanged: (_) => _toggleVideo(),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error!, style: t.bodyLarge),
              ),
            PrimaryButton(
              label: context.tr('call_join'),
              loading: _stage == _Stage.joining,
              onPressed: _local == null ? null : _join,
            ),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: _remoteJoined
                  ? RTCVideoView(
                      _remoteR,
                      objectFit:
                          RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                    )
                  : Center(
                      child: Text(
                        context.tr('call_waiting'),
                        style: t.titleLarge!.copyWith(color: Colors.white),
                      ),
                    ),
            ),
            if (_videoOn)
              Positioned(
                top: 16,
                right: 16,
                width: 96,
                height: 128,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: RTCVideoView(
                    _localR,
                    mirror: true,
                    objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                  ),
                ),
              ),
            if (_poor)
              Positioned(
                top: 16,
                left: 16,
                right: 130,
                child: SoftCard(
                  tint: Tint.butter,
                  padding: const EdgeInsets.all(12),
                  child: Text(context.tr('call_poor'), style: t.bodySmall),
                ),
              ),
            Positioned(
              bottom: 24,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _CallButton(
                    icon: _muted ? LucideIcons.micOff : LucideIcons.mic,
                    label: context.tr('call_mute'),
                    onTap: () {
                      setState(() => _muted = !_muted);
                      for (final tr
                          in _local?.getAudioTracks() ?? <MediaStreamTrack>[]) {
                        tr.enabled = !_muted;
                      }
                    },
                  ),
                  const SizedBox(width: 16),
                  _CallButton(
                    icon: _videoOn ? LucideIcons.video : LucideIcons.videoOff,
                    label: context.tr('call_video'),
                    onTap: _toggleVideo,
                  ),
                  const SizedBox(width: 16),
                  _CallButton(
                    icon: LucideIcons.volume2,
                    label: context.tr('call_speaker'),
                    onTap: () {
                      setState(() => _speaker = !_speaker);
                      Helper.setSpeakerphoneOn(_speaker);
                    },
                  ),
                  const SizedBox(width: 16),
                  _CallButton(
                    icon: LucideIcons.phoneOff,
                    label: context.tr('call_end'),
                    onTap: _end,
                    danger: true,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CallButton extends StatelessWidget {
  const _CallButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: InkResponse(
      onTap: onTap,
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: danger ? const Color(0xFF8A3B3B) : Colors.white24,
        ),
        child: Icon(icon, color: Colors.white),
      ),
    ),
  );
}

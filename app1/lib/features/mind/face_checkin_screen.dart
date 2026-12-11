import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/l10n/strings.dart';
import '../../core/providers.dart';
import '../../core/ui/components.dart';

class FaceCheckinScreen extends ConsumerStatefulWidget {
  const FaceCheckinScreen({super.key});

  @override
  ConsumerState<FaceCheckinScreen> createState() => _FaceCheckinScreenState();
}

class _FaceCheckinScreenState extends ConsumerState<FaceCheckinScreen> {
  CameraController? _camera;
  FaceDetector? _detector;
  bool _starting = true;
  bool _processing = false;
  bool _permissionDenied = false;
  String? _error;
  String _mood = 'neutral';
  DateTime? _smileSince;
  double _smileProgress = 0;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    setState(() {
      _starting = true;
      _permissionDenied = false;
      _error = null;
    });
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _permissionDenied = true;
      });
      return;
    }
    try {
      final cameras = await availableCameras();
      final cam = cameras.where((c) => c.lensDirection == CameraLensDirection.front).toList();
      final selected = cam.isNotEmpty ? cam.first : cameras.first;
      final controller = CameraController(
        selected,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: defaultTargetPlatform == TargetPlatform.android
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );
      await controller.initialize();
      _detector = FaceDetector(
        options: FaceDetectorOptions(
          enableClassification: true,
          performanceMode: FaceDetectorMode.fast,
        ),
      );
      await controller.startImageStream(_processImage);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _camera = controller;
        _starting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _processImage(CameraImage image) async {
    if (_processing || _completed || _detector == null || _camera == null) return;
    _processing = true;
    try {
      final input = _inputFromCameraImage(image, _camera!.description);
      if (input == null) return;
      final faces = await _detector!.processImage(input);
      if (!mounted || _completed) return;
      if (faces.isEmpty) {
        setState(() {
          _mood = 'no_face';
          _smileSince = null;
          _smileProgress = 0;
        });
        return;
      }
      final face = faces.first;
      final smile = (face.smilingProbability ?? 0).clamp(0.0, 1.0);
      final mood = _moodFromSmile(smile);
      final now = DateTime.now();
      DateTime? since = _smileSince;
      if (smile >= 0.6) {
        since ??= now;
      } else {
        since = null;
      }
      final progress = since == null ? 0.0 : (now.difference(since).inMilliseconds / 5000).clamp(0.0, 1.0);
      setState(() {
        _mood = mood;
        _smileSince = since;
        _smileProgress = progress;
      });
      if (progress >= 1.0) {
        _complete();
      }
    } catch (_) {
      // Ignore transient frame errors.
    } finally {
      _processing = false;
    }
  }

  String _moodFromSmile(double smile) {
    if (smile >= 0.75) return 'happy';
    if (smile >= 0.45) return 'pleasant';
    if (smile >= 0.2) return 'neutral';
    if (smile >= 0.05) return 'sad';
    return 'angry';
  }

  InputImage? _inputFromCameraImage(CameraImage image, CameraDescription camera) {
    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null) return null;
    final plane = image.planes.first;
    final bytes = Uint8List.fromList(
      image.planes.fold(<int>[], (prev, p) => prev..addAll(p.bytes)),
    );
    final rotation = InputImageRotationValue.fromRawValue(camera.sensorOrientation) ?? InputImageRotation.rotation0deg;
    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  Future<void> _complete() async {
    if (_completed) return;
    _completed = true;
    try {
      await _camera?.stopImageStream();
    } catch (_) {}
    if (!mounted) return;
    ref.read(faceCheckinDoneProvider.notifier).markDone();
  }

  void _skip() {
    ref.read(faceCheckinDoneProvider.notifier).markDone();
  }

  @override
  void dispose() {
    final cam = _camera;
    _camera = null;
    if (cam != null) {
      try {
        cam.stopImageStream();
      } catch (_) {}
      cam.dispose();
    }
    _detector?.close();
    super.dispose();
  }

  String _prompt(BuildContext context) {
    switch (_mood) {
      case 'happy':
        return 'That smile looks amazing on you! Hold it for 5 seconds.';
      case 'pleasant':
        return 'You’re glowing! Keep that smile going a little longer.';
      case 'neutral':
        return 'A small smile can change your whole vibe. Try one now!';
      case 'sad':
        return 'Tough moment? Your smile is stronger than you think.';
      case 'angry':
        return 'Breathe in, let it go, and give me your best smile.';
      case 'no_face':
        return 'Bring your face into the frame — I want to see that smile!';
      default:
        return 'Ready for a quick mood boost? Flash me a smile!';
    }
  }

  IconData _moodIcon() {
    switch (_mood) {
      case 'happy':
      case 'pleasant':
        return LucideIcons.smile;
      case 'neutral':
        return LucideIcons.meh;
      case 'sad':
        return LucideIcons.frown;
      case 'angry':
        return LucideIcons.angry;
      default:
        return LucideIcons.scanFace;
    }
  }

  Color get _smileColor => _smileProgress > 0 ? const Color(0xFF22C55E) : const Color(0xFFEF4444);
  String get _smileStatus => _smileProgress > 0 ? 'Smiling detected' : 'Waiting for a smile';

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return AppScaffold(
      title: context.tr('face_checkin_title'),
      showBack: false,
      scroll: false,
      padBottomForNav: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.tr('face_checkin_subtitle'), textAlign: TextAlign.center),
          const SizedBox(height: 12),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Container(
                color: Colors.black,
                child: _starting
                    ? const Center(child: CircularProgressIndicator(color: Colors.white))
                    : _permissionDenied
                        ? _PermissionView(onAllow: _init, onSkip: _skip)
                        : _error != null
                            ? _ErrorView(error: _error!, onRetry: _init, onSkip: _skip)
                            : camera != null && camera.value.isInitialized
                                ? Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      FittedBox(
                                        fit: BoxFit.cover,
                                        child: SizedBox(
                                          width: camera.value.previewSize?.height ?? 1,
                                          height: camera.value.previewSize?.width ?? 1,
                                          child: CameraPreview(camera),
                                        ),
                                      ),
                                      Container(
                                        decoration: BoxDecoration(
                                          border: Border.all(color: _smileColor.withValues(alpha: 0.9), width: 4),
                                          borderRadius: BorderRadius.circular(28),
                                        ),
                                      ),
                                      Positioned(
                                        top: 16,
                                        left: 16,
                                        right: 16,
                                        child: _StatusPill(color: _smileColor, text: _smileStatus),
                                      ),
                                      Align(
                                        alignment: Alignment.bottomCenter,
                                        child: Container(
                                          margin: const EdgeInsets.all(16),
                                          padding: const EdgeInsets.all(16),
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(alpha: 0.55),
                                            borderRadius: BorderRadius.circular(20),
                                            border: Border.all(color: Colors.white24),
                                          ),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Row(
                                                mainAxisAlignment: MainAxisAlignment.center,
                                                children: [
                                                  Icon(_moodIcon(), size: 30, color: Colors.white),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    context.tr('face_mood_${_mood == 'no_face' ? 'neutral' : _mood}'),
                                                    style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 8),
                                              Text(
                                                _prompt(context),
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.3),
                                              ),
                                              const SizedBox(height: 14),
                                              ClipRRect(
                                                borderRadius: BorderRadius.circular(999),
                                                child: LinearProgressIndicator(
                                                  minHeight: 10,
                                                  value: _smileProgress,
                                                  backgroundColor: Colors.white24,
                                                  valueColor: AlwaysStoppedAnimation<Color>(_smileColor),
                                                ),
                                              ),
                                              const SizedBox(height: 8),
                                              Text(
                                                _smileProgress > 0 ? '${(_smileProgress * 5).toStringAsFixed(1)}s / 5.0s — keep smiling!' : 'Smile for 5 seconds to continue',
                                                style: const TextStyle(color: Colors.white70),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  )
                                : _ErrorView(error: context.tr('generic_error'), onRetry: _init, onSkip: _skip),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SecondaryButton(
            label: context.tr('skip_for_now'),
            icon: LucideIcons.chevronRight,
            onPressed: _skip,
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _PermissionView extends StatelessWidget {
  const _PermissionView({required this.onAllow, required this.onSkip});
  final VoidCallback onAllow;
  final VoidCallback onSkip;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(LucideIcons.cameraOff, size: 48, color: Colors.white70),
          const SizedBox(height: 12),
          Text(context.tr('face_camera_permission'), style: const TextStyle(color: Colors.white), textAlign: TextAlign.center),
          const SizedBox(height: 16),
          PrimaryButton(label: context.tr('face_allow_camera'), onPressed: onAllow),
          const SizedBox(height: 8),
          SecondaryButton(label: context.tr('skip_for_now'), onPressed: onSkip),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.error, required this.onRetry, required this.onSkip});
  final String error;
  final VoidCallback onRetry;
  final VoidCallback onSkip;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(LucideIcons.triangleAlert, size: 48, color: Colors.white70),
          const SizedBox(height: 12),
          Text(error, style: const TextStyle(color: Colors.white70), textAlign: TextAlign.center, maxLines: 4),
          const SizedBox(height: 16),
          PrimaryButton(label: context.tr('retry'), onPressed: onRetry),
          const SizedBox(height: 8),
          SecondaryButton(label: context.tr('skip_for_now'), onPressed: onSkip),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.color, required this.text});
  final Color color;
  final String text;
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      ),
    );
  }
}
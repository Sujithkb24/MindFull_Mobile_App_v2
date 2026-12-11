import 'dart:async';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';

import '../data/repositories.dart';
import '../providers.dart';

/// Top-level background handler (required by firebase_messaging). Payloads carry a
/// route and ids only, never sensitive text.
@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {}

const _channels = <AndroidNotificationChannel>[
  AndroidNotificationChannel('general', 'General', importance: Importance.defaultImportance),
  AndroidNotificationChannel('reminders', 'Reminders', importance: Importance.high),
  AndroidNotificationChannel('safety', 'Safety notices', importance: Importance.max),
  AndroidNotificationChannel('weekly', 'Weekly summary', importance: Importance.low),
];

/// Allow-list of in-app routes a notification may open. Unknown links are ignored.
String? routeForNotification(String? type, Map<String, dynamic> data, {required bool isParent}) {
  final studentId = data['studentId']?.toString();
  final safeId = studentId != null && RegExp(r'^[A-Za-z0-9_\-]{1,64}$').hasMatch(studentId);
  switch (type) {
    case 'appointment_reminder':
    case 'request_update':
      return isParent ? null : '/s/me/counselling';
    case 'recommendations':
      return isParent ? null : '/s/me/recommendations';
    case 'insight':
      return isParent ? null : '/s/me/activity';
    case 'nudge':
      return isParent ? null : '/s/mind/mood/new';
    case 'parent_crisis':
      return (isParent && safeId) ? '/p/crisis/$studentId' : null;
    case 'parent_weekly':
      return (isParent && safeId) ? '/p/child/$studentId' : null;
  }
  return null;
}

class NotificationService {
  NotificationService(this.ref);
  final Ref ref;
  final _local = FlutterLocalNotificationsPlugin();
  String? pendingRoute; // held until the session is ready
  final _routes = StreamController<String>.broadcast();
  Stream<String> get routes => _routes.stream;
  bool _inited = false;
  bool isParent = false;

  Future<void> init() async {
    if (_inited) return;
    _inited = true;
    await _local.initialize(
      const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      onDidReceiveNotificationResponse: (r) => _handleRoute(r.payload),
    );
    final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    for (final c in _channels) {
      await android?.createNotificationChannel(c);
    }
    FirebaseMessaging.onMessage.listen(_showForeground);
    FirebaseMessaging.onMessageOpenedApp.listen((m) => _handleData(m.data));
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null) _handleData(initial.data);
    FirebaseMessaging.instance.onTokenRefresh.listen((t) => registerToken(token: t));
  }

  Future<bool> requestPermission() async {
    final s = await Permission.notification.request();
    return s.isGranted;
  }

  Future<void> registerToken({String? token}) async {
    try {
      final prefs = ref.read(prefsProvider);
      final t = token ?? await FirebaseMessaging.instance.getToken();
      if (t == null) return;
      var deviceId = prefs.getString('deviceId');
      deviceId ??= const Uuid().v4();
      await prefs.setString('deviceId', deviceId);
      final info = await DeviceInfoPlugin().androidInfo;
      await ref.read(reposProvider).registerDevice({
        'deviceId': deviceId,
        'fcmToken': t,
        'platform': 'android',
        'appVersion': ref.read(appVersionProvider),
        'model': info.model,
      });
    } catch (e) {
      if (kDebugMode) debugPrint('device registration failed');
    }
  }

  void _showForeground(RemoteMessage m) {
    final channel = (m.data['channel'] ?? 'general').toString();
    // Generic lock-screen text; the server sends no sensitive content.
    _local.show(
      m.hashCode,
      m.notification?.title ?? 'MindFull',
      m.notification?.body ?? '',
      NotificationDetails(
        android: AndroidNotificationDetails(channel, channel,
            importance: channel == 'safety' ? Importance.max : Importance.high,
            priority: Priority.high,
            visibility: NotificationVisibility.private),
      ),
      payload: _payloadOf(m.data),
    );
  }

  String _payloadOf(Map<String, dynamic> d) =>
      '${d['type'] ?? ''}|${d['studentId'] ?? ''}';

  void _handleRoute(String? payload) {
    if (payload == null) return;
    final parts = payload.split('|');
    _handleData({'type': parts[0], if (parts.length > 1 && parts[1].isNotEmpty) 'studentId': parts[1]});
  }

  void _handleData(Map<String, dynamic> data) {
    final r = routeForNotification(data['type']?.toString(), data, isParent: isParent);
    if (r == null) return;
    pendingRoute = r;
    _routes.add(r);
  }

  String? takePending() {
    final r = pendingRoute;
    pendingRoute = null;
    return r;
  }
}

final notificationServiceProvider = Provider<NotificationService>((ref) => NotificationService(ref));

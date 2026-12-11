import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite_sqlcipher/sqflite.dart' show ConflictAlgorithm;
import 'package:uuid/uuid.dart';

import '../auth/session_state.dart';
import '../network/api_client.dart';
import '../network/failures.dart';
import '../providers.dart';
import '../storage/database.dart';
import '../storage/outbox_service.dart';

const _uuid = Uuid();
const _recommendationsCacheKey = 'recommendations_v2';

/// DTO field names follow the backend document. If the OpenAPI file differs,
/// change them here only.
class Repos {
  Repos(this.api, this.db, this.outbox);
  final ApiClient api;
  final AppDatabase db;
  final OutboxService outbox;

  // ---------- Auth ----------
  Future<MeDto> me() async => MeDto((await api.get('/auth/me')).map);

  Future<void> registerProfile({
    required String displayName,
    required String dateOfBirth,
    required String locale,
    required String timezone,
  }) => api.post(
    '/auth/register-profile',
    body: {
      'displayName': displayName,
      'dateOfBirth': dateOfBirth,
      'locale': locale,
      'timezone': timezone,
    },
  );

  Future<String> regenerateAlias() async =>
      ((await api.post('/students/me/alias/regenerate')).map['alias'] ?? '')
          .toString();

  // Parent phone verification (Twilio Verify through the backend)
  Future<void> startParentOtp(String phone, {String? inviteCode}) => api.post(
    '/parents/otp/start',
    noAuth: true,
    body: {'phone': phone, if (inviteCode != null) 'inviteCode': inviteCode},
  );

  /// Returns the Firebase custom token.
  Future<String> verifyParentOtp(
    String phone,
    String code, {
    String? inviteCode,
  }) async {
    final r = await api.post(
      '/parents/otp/verify',
      noAuth: true,
      body: {
        'phone': phone,
        'code': code,
        if (inviteCode != null) 'inviteCode': inviteCode,
      },
    );
    return (r.map['customToken'] ?? r.map['token'] ?? '').toString();
  }

  Future<void> registerParent({
    required String inviteCode,
    required String relation,
    required String language,
  }) => api.post(
    '/parents/register',
    body: {
      'inviteCode': inviteCode,
      'relation': relation,
      'language': language,
    },
  );

  // ---------- Config ----------
  Future<Map<String, dynamic>> publicConfig() async {
    final r = await api.request('GET', '/config/public', noAuth: true);
    return r.map;
  }

  // ---------- Student profile / onboarding / consent ----------
  Future<Map<String, dynamic>> student() async =>
      (await api.get('/students/me')).map;
  Future<void> saveOnboarding(Map<String, dynamic> body) =>
      api.put('/students/me/onboarding', body: body);
  Future<void> updateUser(Map<String, dynamic> body) =>
      api.patch('/users/me', body: body);

  Future<Map<String, dynamic>> consents() async =>
      (await api.get('/consents/me')).map;
  Future<void> saveConsents(Map<String, dynamic> scopes) =>
      api.put('/consents/me', body: scopes);
  Future<void> saveParentConsent(Map<String, dynamic> body) =>
      api.put('/consents/me/parent', body: body);
  Future<List<dynamic>> sharingSummary() async =>
      (await api.get('/students/me/sharing-summary')).list;
  Future<void> acceptPolicy(String version) =>
      api.post('/consents/me/policy', body: {'policyVersion': version});

  Future<void> revealIdentity(String counsellorId) =>
      api.post('/counselling/links/$counsellorId/reveal-identity');
  Future<void> endCounsellorLink() =>
      api.post('/students/me/counsellor-link/end');

  // Guardians
  Future<void> inviteGuardian({
    required String relation,
    String? phone,
    String? email,
  }) => api.post(
    '/students/me/guardians/invite',
    body: {
      'relation': relation,
      if (phone != null && phone.isNotEmpty) 'phone': phone,
      if (email != null && email.isNotEmpty) 'email': email,
    },
  );
  Future<List<dynamic>> guardians() async =>
      (await api.get('/students/me/guardians')).list;
  Future<void> resendGuardianInvite(String id) =>
      api.post('/students/me/guardians/invites/$id/resend');
  Future<void> revokeGuardian(String id) =>
      api.delete('/students/me/guardians/$id');

  // ---------- Assessments ----------
  Future<List<dynamic>> instruments(String lang) async {
    final key = 'instruments_$lang';
    try {
      final r = await api.get(
        '/assessments/instruments',
        query: {'lang': lang},
      );
      await db.cachePut(key, r.data, const Duration(hours: 24));
      return r.list;
    } on NetworkFailure {
      final c = await db.cacheGet(key);
      if (c != null) return c.body as List;
      rethrow;
    }
  }

  Future<Map<String, dynamic>> instrument(String id, String lang) async {
    final key = 'instrument_${id}_$lang';
    try {
      final r = await api.get(
        '/assessments/instruments/$id',
        query: {'lang': lang},
      );
      await db.cachePut(key, r.data, const Duration(hours: 24));
      return r.map;
    } on NetworkFailure {
      final c = await db.cacheGet(key);
      if (c != null) return Map<String, dynamic>.from(c.body as Map);
      rethrow;
    }
  }

  Future<Map<String, dynamic>> submitAssessment({
    required String instrumentId,
    required Map<String, dynamic> answers,
    required String idempotencyKey,
    String context = 'self',
  }) async => (await api.post(
    '/assessments/submissions',
    body: {
      'instrumentId': instrumentId,
      'context': context,
      'answers': answers,
    },
    idempotencyKey: idempotencyKey,
  )).map;

  Future<List<dynamic>> assessmentHistory() async =>
      (await api.get('/assessments/submissions')).list;
  Future<Map<String, dynamic>> latestAssessments() async =>
      (await api.get('/assessments/summary/latest')).map;

  // Drafts (local)
  Future<Map<String, dynamic>?> loadDraft(String instrumentId) async {
    final r = await db.db.query(
      'assessment_drafts',
      where: 'instrument_id=?',
      whereArgs: [instrumentId],
      limit: 1,
    );
    if (r.isEmpty) return null;
    return {
      'answers': Map<String, dynamic>.from(
        jsonDecode(r.first['answers'] as String) as Map,
      ),
      'idempotencyKey': r.first['idempotency_key'],
    };
  }

  Future<String> saveDraft(
    String instrumentId,
    String? version,
    String lang,
    Map<String, dynamic> answers, {
    String? idempotencyKey,
  }) async {
    final key = idempotencyKey ?? _uuid.v4();
    await db.db.insert('assessment_drafts', {
      'instrument_id': instrumentId,
      'version': version,
      'lang': lang,
      'answers': jsonEncode(answers),
      'idempotency_key': key,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return key;
  }

  Future<void> clearDraft(String instrumentId) => db.db.delete(
    'assessment_drafts',
    where: 'instrument_id=?',
    whereArgs: [instrumentId],
  );

  // ---------- Mood (offline first) ----------
  Future<void> logMood({
    required int mood,
    int? energy,
    int? stress,
    List<String> tags = const [],
    String? note,
  }) async {
    final localId = _uuid.v4();
    final now = DateTime.now();
    final date =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    await db.db.insert('mood_entries', {
      'local_id': localId,
      'mood': mood,
      'energy': energy,
      'stress': stress,
      'tags': jsonEncode(tags),
      'note': note,
      'local_date': date,
      'created_at': now.millisecondsSinceEpoch,
    });
    await outbox.enqueue(
      kind: 'mood',
      method: 'POST',
      path: '/mood',
      ref: localId,
      body: {
        'mood': mood,
        if (energy != null) 'energy': energy,
        if (stress != null) 'stress': stress,
        'tags': tags,
        if (note != null && note.isNotEmpty) 'note': note,
        'date': date,
        'loggedAt': now.toUtc().toIso8601String(),
      },
    );
    await db.cacheDelete(_recommendationsCacheKey);
  }

  Future<List<Map<String, Object?>>> localMoods({int days = 30}) async {
    final cutoff = DateTime.now()
        .subtract(Duration(days: days))
        .millisecondsSinceEpoch;
    return db.db.query(
      'mood_entries',
      where: 'created_at>=?',
      whereArgs: [cutoff],
      orderBy: 'created_at DESC',
    );
  }

  Future<void> deleteMood(String localId, {String? serverId}) async {
    await outbox.removeByRef(localId);
    await db.db.delete(
      'mood_entries',
      where: 'local_id=?',
      whereArgs: [localId],
    );
    await db.cacheDelete(_recommendationsCacheKey);
    if (serverId != null) await api.delete('/mood/$serverId');
  }

  Future<Map<String, dynamic>> moodStats({int days = 30}) async {
    try {
      final r = await api.get('/mood/stats', query: {'days': days});
      await db.cachePut('mood_stats_$days', r.data, const Duration(hours: 1));
      return r.map;
    } on NetworkFailure {
      final c = await db.cacheGet('mood_stats_$days');
      if (c != null) return Map<String, dynamic>.from(c.body as Map);
      rethrow;
    }
  }

  // ---------- Recommendations and resources ----------
  Future<Map<String, dynamic>> recommendations({
    bool force = false,
    String? query,
    Map<String, Object?>? healthMetrics,
  }) async {
    final q = query?.trim() ?? '';
    final key = q.isEmpty
        ? _recommendationsCacheKey
        : '${_recommendationsCacheKey}_q_${q.toLowerCase()}';
    final cacheKey = healthMetrics == null ? key : '${key}_health_opt_in';
    if (!force) {
      final c = await db.cacheGet(cacheKey, allowStale: false);
      if (c != null) return Map<String, dynamic>.from(c.body as Map);
    }
    try {
      final r = healthMetrics == null
          ? await api.get(
              '/recommendations',
              query: q.isEmpty ? null : {'q': q},
              receiveTimeout: const Duration(seconds: 45),
            )
          : await api.post(
              '/recommendations/refresh',
              body: {
                if (q.isNotEmpty) 'query': q,
                'healthMetrics': healthMetrics,
              },
              receiveTimeout: const Duration(seconds: 45),
            );
      await db.cachePut(
        cacheKey,
        r.data,
        Duration(minutes: q.isEmpty ? 30 : 10),
      );
      return r.map;
    } on NetworkFailure {
      final c = await db.cacheGet(cacheKey);
      if (c != null) return Map<String, dynamic>.from(c.body as Map);
      rethrow;
    }
  }

  Future<Map<String, dynamic>> refreshRecommendations() =>
      recommendations(force: true);

  Future<Map<String, dynamic>> voiceSearchRecommendations(
    String text, {
    Map<String, Object?>? healthMetrics,
  }) async {
    final r = await api.post(
      '/recommendations/voice-search',
      body: {
        'text': text,
        if (healthMetrics != null) 'healthMetrics': healthMetrics,
      },
      receiveTimeout: const Duration(seconds: 60),
    );
    final data = r.map;
    final topic = (data['extractedTopic'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    if (topic.isNotEmpty) {
      final cacheKey = healthMetrics == null
          ? '${_recommendationsCacheKey}_q_$topic'
          : '${_recommendationsCacheKey}_q_${topic}_health_opt_in';
      await db.cachePut(cacheKey, data, const Duration(minutes: 10));
    }
    return data;
  }

  Future<List<dynamic>> resources({
    String? category,
    String? type,
    String? tag,
    String? lang,
    String? audience,
  }) async {
    final r = await api.get(
      '/resources',
      query: {
        if (category != null) 'category': category,
        if (type != null) 'type': type,
        if (tag != null) 'tag': tag,
        if (lang != null) 'language': lang,
        if (audience != null) 'audience': audience,
      },
    );
    return r.list;
  }

  // ---------- Chat ----------
  Future<Map<String, dynamic>> createChatSession(String language) async =>
      (await api.post('/chat/sessions', body: {'language': language})).map;
  Future<List<dynamic>> chatSessions() async =>
      (await api.get('/chat/sessions')).list;
  Future<ApiResult> chatMessages(String sessionId, {String? cursor}) => api.get(
    '/chat/sessions/$sessionId/messages',
    query: {'limit': 20, if (cursor != null) 'cursor': cursor},
  );
  Future<Map<String, dynamic>> sendChat(String sessionId, String text) async =>
      (await api.post(
        '/chat/sessions/$sessionId/messages',
        body: {'text': text},
        receiveTimeout: const Duration(seconds: 30),
      )).map;
  Future<void> deleteChatSession(String id) => api.delete('/chat/sessions/$id');
  Future<void> chatFeedback(String messageId, bool helpful, {String? reason}) =>
      api.post(
        '/chat/messages/$messageId/feedback',
        body: {'helpful': helpful, if (reason != null) 'reason': reason},
      );

  // ---------- Games ----------
  Future<Map<String, dynamic>> gameCatalogue() async {
    try {
      final r = await api.get('/games');
      await db.cachePut('games', r.data, const Duration(hours: 24));
      return {'games': r.data};
    } on NetworkFailure {
      final c = await db.cacheGet('games');
      return {'games': c?.body ?? const []};
    }
  }

  Future<Map<String, dynamic>> gameStats() async =>
      (await api.get('/games/stats')).map;
  Future<List<dynamic>> achievements() async =>
      (await api.get('/achievements')).list;

  Future<void> submitGameSession(Map<String, dynamic> body) async {
    final id = _uuid.v4();
    await db.db.insert('game_sessions_local', {
      'id': id,
      'game_type': body['gameType'],
      'score': body['score'],
      'duration_sec': body['durationSec'],
      'ended_at': DateTime.now().millisecondsSinceEpoch,
    });
    await outbox.enqueue(
      kind: 'game',
      method: 'POST',
      path: '/games/sessions',
      body: body,
      ref: id,
    );
  }

  // ---------- Activity ----------
  Future<void> queueDaily(
    String date,
    Map<String, dynamic> body,
    String hash,
  ) async {
    await outbox.enqueue(
      kind: 'activity',
      method: 'PUT',
      path: '/activity/daily/$date',
      body: body,
      idempotencyKey: _uuid.v5(Namespace.url.value, 'activity-$date-$hash'),
    );
  }

  Future<void> queueBatch(List<Map<String, dynamic>> days) => outbox.enqueue(
    kind: 'activity',
    method: 'POST',
    path: '/activity/daily/batch',
    body: {'days': days},
  );

  Future<List<dynamic>> activityRange({int days = 7}) async =>
      (await api.get('/activity/daily', query: {'days': days})).list;
  Future<Map<String, dynamic>> activitySummary() async =>
      (await api.get('/activity/summary', query: {'range': 'week'})).map;
  Future<Map<String, dynamic>> activityGoals() async =>
      (await api.get('/activity/goals')).map;
  Future<void> saveActivityGoals(Map<String, dynamic> body) =>
      api.put('/activity/goals', body: body);
  Future<List<dynamic>> activityInsights() async =>
      (await api.get('/activity/insights')).list;
  Future<void> dismissInsight(String id) =>
      api.patch('/activity/insights/$id', body: {'status': 'dismissed'});

  // ---------- Counselling ----------
  Future<List<dynamic>> counsellingRequests() async =>
      (await api.get('/counselling/requests')).list;
  Future<Map<String, dynamic>> createCounsellingRequest(
    Map<String, dynamic> body, {
    required String idempotencyKey,
  }) async => (await api.post(
    '/counselling/requests',
    body: body,
    idempotencyKey: idempotencyKey,
  )).map;
  Future<void> cancelCounsellingRequest(String id) =>
      api.patch('/counselling/requests/$id', body: {'status': 'cancelled'});
  Future<Map<String, dynamic>?> myCounsellor() async {
    try {
      return (await api.get('/students/me/counsellor')).map;
    } on NotFoundFailure {
      return null;
    }
  }

  Future<List<dynamic>> appointments() async {
    try {
      final r = await api.get('/counselling/appointments');
      await db.cachePut('appointments', r.data, const Duration(hours: 24));
      return r.list;
    } on NetworkFailure {
      final c = await db.cacheGet('appointments');
      if (c != null) return c.body as List;
      rethrow;
    }
  }

  Future<void> cancelAppointment(String id, String reason) => api.post(
    '/counselling/appointments/$id/cancel',
    body: {'reason': reason},
  );
  Future<void> rescheduleRequest(String id) =>
      api.post('/counselling/appointments/$id/reschedule-request');
  Future<void> counsellorChange() => api.post('/counselling/counsellor-change');

  // ---------- Calls ----------
  Future<Map<String, dynamic>> joinRoom(String roomId) async =>
      (await api.post('/calls/rooms/$roomId/join')).map;
  Future<Map<String, dynamic>> iceServers(String roomId) async =>
      (await api.get('/calls/rooms/$roomId/ice-servers')).map;
  Future<void> endRoom(String roomId) => api.post('/calls/rooms/$roomId/end');

  // ---------- Notifications / devices ----------
  Future<ApiResult> notifications({String? cursor, bool unreadOnly = false}) =>
      api.get(
        '/notifications',
        query: {
          'limit': 20,
          if (cursor != null) 'cursor': cursor,
          if (unreadOnly) 'unread': true,
        },
      );
  Future<void> markRead(String id) => api.patch('/notifications/$id/read');
  Future<void> markAllRead() => api.post('/notifications/read-all');
  Future<Map<String, dynamic>> notificationSettings() async =>
      (await api.get('/notifications/settings')).map;
  Future<void> saveNotificationSettings(Map<String, dynamic> b) =>
      api.put('/notifications/settings', body: b);
  Future<void> registerDevice(Map<String, dynamic> b) =>
      api.post('/users/me/devices', body: b);
  Future<void> unregisterDevice(String id) =>
      api.delete('/users/me/devices/$id');

  // ---------- Account ----------
  Future<void> exportData() => api.post('/users/me/export');
  Future<void> deleteAccount() => api.delete('/users/me');
  Future<void> cancelDeletion() => api.post('/users/me/deletion/cancel');

  // ---------- Parent ----------
  Future<Map<String, dynamic>> parentMe() async =>
      (await api.get('/parents/me')).map;
  Future<void> updateParent(Map<String, dynamic> b) =>
      api.patch('/parents/me', body: b);
  Future<List<dynamic>> children() async {
    try {
      final r = await api.get('/parents/children');
      await db.cachePut('children', r.data, const Duration(days: 7));
      return r.list;
    } on NetworkFailure {
      final c = await db.cacheGet('children');
      if (c != null) return c.body as List;
      rethrow;
    }
  }

  /// Returns progress plus the cached time when served from the cache.
  Future<({Map<String, dynamic> data, DateTime? cachedAt})> progress(
    String id,
  ) async {
    final key = 'progress_$id';
    try {
      final r = await api.get('/parents/children/$id/progress');
      await db.cachePut(key, r.data, const Duration(days: 30));
      return (data: r.map, cachedAt: null);
    } on NetworkFailure {
      final c = await db.cacheGet(key);
      if (c != null) {
        return (
          data: Map<String, dynamic>.from(c.body as Map),
          cachedAt: c.fetchedAt,
        );
      }
      rethrow;
    }
  }

  Future<List<dynamic>> progressHistory(String id, {int weeks = 12}) async =>
      (await api.get(
        '/parents/children/$id/progress/history',
        query: {'weeks': weeks},
      )).list;
  Future<void> guardianConsent(String id, Map<String, dynamic> purposes) =>
      api.put('/parents/children/$id/guardian-consent', body: purposes);
  Future<void> withdrawGuardianConsent(String id) =>
      api.delete('/parents/children/$id/guardian-consent');
  Future<Map<String, dynamic>> supportInfo(String id) async {
    final key = 'support_info_$id';
    try {
      final r = await api.get('/parents/children/$id/support-info');
      await db.cachePut(key, r.data, const Duration(days: 7));
      return r.map;
    } on NetworkFailure {
      final c = await db.cacheGet(key);
      if (c != null) return Map<String, dynamic>.from(c.body as Map);
      rethrow;
    }
  }
}

final reposProvider = Provider<Repos>(
  (ref) => Repos(
    ref.read(apiClientProvider),
    ref.read(databaseProvider),
    ref.read(outboxProvider),
  ),
);

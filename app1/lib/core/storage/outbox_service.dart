import 'dart:async';
import 'dart:convert';

import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../network/api_client.dart';
import '../network/failures.dart';
import 'database.dart';

/// Durable queue for offline writes. Every item carries an Idempotency-Key that
/// is created once and reused on every retry, so a retry never duplicates data.
class OutboxService {
  OutboxService(this._db, this._api);
  final AppDatabase _db;
  final ApiClient _api;
  Timer? _debounce;
  bool _flushing = false;
  bool _paused = false;

  /// Backoff: 30s, 2m, 10m, 1h, then 6h.
  static const _backoff = [30, 120, 600, 3600, 21600];
  static Duration backoff(int attempts) =>
      Duration(seconds: _backoff[attempts.clamp(0, _backoff.length - 1)]);

  Future<int> enqueue({
    required String kind,
    required String method,
    required String path,
    required Map<String, dynamic> body,
    String? idempotencyKey,
    String? ref,
  }) async {
    final id = await _db.db.insert('outbox', {
      'kind': kind,
      'method': method,
      'path': path,
      'payload': jsonEncode(body),
      'idempotency_key': idempotencyKey ?? const Uuid().v4(),
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'ref': ref,
    });
    scheduleFlush();
    return id;
  }

  void scheduleFlush() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), flush);
  }

  void resume() {
    _paused = false;
    scheduleFlush();
  }

  /// Edit the payload of a not-yet-sent item (e.g. a mood edited before sync).
  Future<void> updatePayloadByRef(String ref, Map<String, dynamic> body) => _db.db
      .update('outbox', {'payload': jsonEncode(body)},
          where: "ref=? AND status='pending'", whereArgs: [ref]);

  Future<void> removeByRef(String ref) =>
      _db.db.delete('outbox', where: 'ref=?', whereArgs: [ref]);

  Future<void> flush() async {
    if (_flushing || _paused) return;
    _flushing = true;
    try {
      // purge items older than 30 days
      final cutoff = DateTime.now().subtract(const Duration(days: 30)).millisecondsSinceEpoch;
      await _db.db.delete('outbox', where: 'created_at<?', whereArgs: [cutoff]);
      final now = DateTime.now().millisecondsSinceEpoch;
      final rows = await _db.db.query('outbox',
          where: "status='pending' AND next_attempt<=?",
          whereArgs: [now],
          orderBy: 'id ASC',
          limit: 20);
      for (final r in rows) {
        final id = r['id'] as int;
        final attempts = r['attempts'] as int;
        try {
          await _api.send(r['method'] as String, r['path'] as String,
              jsonDecode(r['payload'] as String),
              idempotencyKey: r['idempotency_key'] as String);
          await _db.db.delete('outbox', where: 'id=?', whereArgs: [id]);
          await _markSynced(r);
        } on NetworkFailure {
          await _reschedule(id, attempts, backoff(attempts));
          break; // stop and try later
        } on RateLimitedFailure catch (e) {
          await _reschedule(id, attempts, e.retryAfter ?? backoff(attempts));
          break;
        } on ValidationFailure {
          await _fail(id, 'validation'); // never retried
        } on ForbiddenFailure catch (e) {
          if (e.code == 'guardian_consent_required') {
            _paused = true;
            break;
          }
          await _fail(id, e.code);
        } on AppFailure {
          await _reschedule(id, attempts, backoff(attempts));
        }
      }
    } finally {
      _flushing = false;
    }
  }

  Future<void> _markSynced(Map<String, Object?> r) async {
    final kind = r['kind'] as String;
    final ref = r['ref'] as String?;
    if (ref == null) return;
    if (kind == 'mood') {
      await _db.db.update('mood_entries', {'synced': 1},
          where: 'local_id=?', whereArgs: [ref]);
    } else if (kind == 'game') {
      await _db.db.update('game_sessions_local', {'synced': 1},
          where: 'id=?', whereArgs: [ref]);
    }
  }

  Future<void> _reschedule(int id, int attempts, Duration d) => _db.db.update(
      'outbox',
      {
        'attempts': attempts + 1,
        'next_attempt': DateTime.now().add(d).millisecondsSinceEpoch,
      },
      where: 'id=?',
      whereArgs: [id]);

  Future<void> _fail(int id, String err) => _db.db.update(
      'outbox', {'status': 'failed', 'last_error': err},
      where: 'id=?', whereArgs: [id]);

  // ---- Sync problems list ----
  Future<List<Map<String, Object?>>> failed() =>
      _db.db.query('outbox', where: "status='failed'", orderBy: 'id DESC');

  Future<void> retry(int id) async {
    await _db.db.update('outbox', {'status': 'pending', 'attempts': 0, 'next_attempt': 0},
        where: 'id=?', whereArgs: [id]);
    scheduleFlush();
  }

  Future<void> discard(int id) => _db.db.delete('outbox', where: 'id=?', whereArgs: [id]);

  Future<int> pendingCount() async => Sqflite.firstIntValue(await _db.db
          .rawQuery("SELECT COUNT(*) FROM outbox WHERE status='pending'")) ??
      0;
}

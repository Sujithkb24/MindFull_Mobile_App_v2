import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_sqlcipher/sqflite.dart';

/// Encrypted SQLite (SQLCipher). The key is random, created on first launch and
/// held in the Android Keystore through flutter_secure_storage.
class AppDatabase {
  AppDatabase(this.db);
  final Database db;

  static const _keyName = 'db_key_v1';

  static Future<AppDatabase> open() async {
    const secure = FlutterSecureStorage();
    var key = await secure.read(key: _keyName);
    if (key == null) {
      final r = Random.secure();
      key = base64UrlEncode(List<int>.generate(32, (_) => r.nextInt(256)));
      await secure.write(key: _keyName, value: key);
    }
    final path = p.join(await getDatabasesPath(), 'mindfull.db');
    final db = await openDatabase(
      path,
      password: key,
      version: 2,
      onCreate: (db, v) async {
        await db.execute('''CREATE TABLE outbox(
        id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, method TEXT NOT NULL,
        path TEXT NOT NULL, payload TEXT NOT NULL, idempotency_key TEXT NOT NULL,
        created_at INTEGER NOT NULL, attempts INTEGER NOT NULL DEFAULT 0,
        next_attempt INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'pending',
        last_error TEXT, ref TEXT)''');
        await db.execute(
          '''CREATE TABLE mood_entries(
        local_id TEXT PRIMARY KEY, server_id TEXT, mood INTEGER NOT NULL,
        energy INTEGER, stress INTEGER, tags TEXT, note TEXT,
        local_date TEXT NOT NULL, created_at INTEGER NOT NULL, synced INTEGER NOT NULL DEFAULT 0)''',
        );
        await db.execute('''CREATE TABLE assessment_drafts(
        instrument_id TEXT PRIMARY KEY, version TEXT, lang TEXT, answers TEXT NOT NULL,
        idempotency_key TEXT NOT NULL, updated_at INTEGER NOT NULL)''');
        await db.execute('''CREATE TABLE game_sessions_local(
        id TEXT PRIMARY KEY, game_type TEXT, score INTEGER, duration_sec INTEGER,
        ended_at INTEGER, synced INTEGER NOT NULL DEFAULT 0)''');
        await db.execute('''CREATE TABLE health_daily_local(
        date TEXT PRIMARY KEY, steps INTEGER, sleep_minutes INTEGER, metrics_json TEXT,
        uploaded_hash TEXT, uploaded_at INTEGER)''');
        await db.execute(
          '''CREATE TABLE cache_entries(
        key TEXT PRIMARY KEY, body TEXT NOT NULL, fetched_at INTEGER NOT NULL, expires_at INTEGER NOT NULL)''',
        );
        await db.execute(
          'CREATE TABLE app_kv(key TEXT PRIMARY KEY, value TEXT)',
        );
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            'ALTER TABLE health_daily_local ADD COLUMN metrics_json TEXT',
          );
        }
      },
    );
    return AppDatabase(db);
  }

  static const personalTables = [
    'outbox',
    'mood_entries',
    'assessment_drafts',
    'game_sessions_local',
    'health_daily_local',
    'cache_entries',
    'app_kv',
  ];

  /// Wipe everything that holds personal data (sign-out, account switch).
  Future<void> wipe() async {
    final b = db.batch();
    for (final t in personalTables) {
      b.delete(t);
    }
    await b.commit(noResult: true);
  }

  // ---- key/value ----
  Future<String?> kvGet(String key) async {
    final r = await db.query(
      'app_kv',
      where: 'key=?',
      whereArgs: [key],
      limit: 1,
    );
    return r.isEmpty ? null : r.first['value'] as String?;
  }

  Future<void> kvSet(String key, String value) => db.insert('app_kv', {
    'key': key,
    'value': value,
  }, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> kvDelete(String key) =>
      db.delete('app_kv', where: 'key=?', whereArgs: [key]);

  // ---- cache ----
  Future<void> cachePut(String key, Object? body, Duration ttl) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.insert('cache_entries', {
      'key': key,
      'body': jsonEncode(body),
      'fetched_at': now,
      'expires_at': now + ttl.inMilliseconds,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> cacheDelete(String key) =>
      db.delete('cache_entries', where: 'key=?', whereArgs: [key]);

  /// Returns cached JSON and its fetch time. Stale data is returned too when
  /// [allowStale] is true (offline read-only views).
  Future<({dynamic body, DateTime fetchedAt, bool fresh})?> cacheGet(
    String key, {
    bool allowStale = true,
  }) async {
    final r = await db.query(
      'cache_entries',
      where: 'key=?',
      whereArgs: [key],
      limit: 1,
    );
    if (r.isEmpty) return null;
    final row = r.first;
    final fresh =
        (row['expires_at'] as int) > DateTime.now().millisecondsSinceEpoch;
    if (!fresh && !allowStale) return null;
    return (
      body: jsonDecode(row['body'] as String),
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(row['fetched_at'] as int),
      fresh: fresh,
    );
  }
}

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:uuid/uuid.dart';

import '../config/env.dart';
import 'failures.dart';

class ApiResult {
  const ApiResult(this.data, this.meta);
  final dynamic data;
  final Map<String, dynamic> meta;
  String? get nextCursor => meta['nextCursor']?.toString();
  Map<String, dynamic> get map =>
      data is Map ? Map<String, dynamic>.from(data as Map) : <String, dynamic>{};
  List<dynamic> get list => data is List ? data as List : const [];
}

class ApiClient {
  ApiClient({
    required String Function() language,
    required String appVersion,
    FirebaseAuth? auth,
  }) : dio = Dio(BaseOptions(
          baseUrl: Env.apiBaseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 20),
          headers: {'Accept': 'application/json'},
        )) {
    final fa = auth ?? FirebaseAuth.instance;
    dio.interceptors.addAll([
      _HeaderInterceptor(language, appVersion),
      _AuthInterceptor(fa),
      _RetryInterceptor(dio, maxRetries: 2),
      _ErrorInterceptor(),
    ]);
  }

  final Dio dio;

  Future<ApiResult> request(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    String? idempotencyKey,
    bool noAuth = false,
    Duration? receiveTimeout,
  }) async {
    try {
      final res = await dio.request<dynamic>(
        path,
        data: body,
        queryParameters: query,
        options: Options(
          method: method,
          receiveTimeout: receiveTimeout,
          extra: {'noAuth': noAuth},
          headers: {
            if (idempotencyKey != null) 'Idempotency-Key': idempotencyKey,
          },
        ),
      );
      final raw = res.data;
      if (raw is Map && raw.containsKey('data')) {
        final meta = raw['meta'] is Map
            ? Map<String, dynamic>.from(raw['meta'] as Map)
            : <String, dynamic>{};
        return ApiResult(raw['data'], meta);
      }
      return ApiResult(raw, const {});
    } on DioException catch (e) {
      final f = e.error;
      throw f is AppFailure ? f : mapToFailure(e);
    }
  }

  Future<ApiResult> get(String path,
          {Map<String, dynamic>? query, Duration? receiveTimeout}) =>
      request('GET', path, query: query, receiveTimeout: receiveTimeout);
  Future<ApiResult> post(String path,
          {Object? body, String? idempotencyKey, bool noAuth = false, Duration? receiveTimeout}) =>
      request('POST', path,
          body: body,
          idempotencyKey: idempotencyKey,
          noAuth: noAuth,
          receiveTimeout: receiveTimeout);
  Future<ApiResult> put(String path, {Object? body, String? idempotencyKey}) =>
      request('PUT', path, body: body, idempotencyKey: idempotencyKey);
  Future<ApiResult> patch(String path, {Object? body, String? idempotencyKey}) =>
      request('PATCH', path, body: body, idempotencyKey: idempotencyKey);
  Future<ApiResult> delete(String path) => request('DELETE', path);

  /// Used by the outbox.
  Future<ApiResult> send(String method, String path, Object? body,
          {String? idempotencyKey}) =>
      request(method, path, body: body, idempotencyKey: idempotencyKey);
}

class _HeaderInterceptor extends Interceptor {
  _HeaderInterceptor(this.language, this.version);
  final String Function() language;
  final String version;
  static const _uuid = Uuid();
  @override
  void onRequest(RequestOptions o, RequestInterceptorHandler h) {
    o.headers['X-Request-Id'] = _uuid.v4();
    o.headers['Accept-Language'] = language();
    o.headers['X-App-Version'] = version;
    h.next(o);
  }
}

class _AuthInterceptor extends Interceptor {
  _AuthInterceptor(this._auth);
  final FirebaseAuth _auth;
  @override
  Future<void> onRequest(RequestOptions o, RequestInterceptorHandler h) async {
    final user = _auth.currentUser;
    if (user != null && o.extra['noAuth'] != true) {
      final token = await user.getIdToken(); // cached, refreshed near expiry
      o.headers['Authorization'] = 'Bearer $token';
    }
    h.next(o);
  }
}

/// Retries idempotent GET requests on network failures only.
class _RetryInterceptor extends Interceptor {
  _RetryInterceptor(this.dio, {required this.maxRetries});
  final Dio dio;
  final int maxRetries;
  @override
  Future<void> onError(DioException e, ErrorInterceptorHandler h) async {
    final o = e.requestOptions;
    final isNet = e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout;
    final attempt = (o.extra['retry'] as int?) ?? 0;
    if (o.method == 'GET' && isNet && attempt < maxRetries) {
      await Future<void>.delayed(Duration(milliseconds: 500 << attempt));
      o.extra['retry'] = attempt + 1;
      try {
        final res = await dio.fetch<dynamic>(o);
        return h.resolve(res);
      } on DioException catch (e2) {
        return h.next(e2);
      }
    }
    h.next(e);
  }
}

class _ErrorInterceptor extends Interceptor {
  @override
  void onError(DioException e, ErrorInterceptorHandler h) {
    h.reject(e.copyWith(error: mapToFailure(e)));
  }
}

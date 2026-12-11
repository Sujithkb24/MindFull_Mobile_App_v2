import 'package:dio/dio.dart';

sealed class AppFailure implements Exception {
  const AppFailure();
}

class NetworkFailure extends AppFailure {
  const NetworkFailure();
}

class UnauthorizedFailure extends AppFailure {
  final String code;
  const UnauthorizedFailure(this.code);
}

class ForbiddenFailure extends AppFailure {
  final String code;
  final Map<String, dynamic>? details;
  const ForbiddenFailure(this.code, [this.details]);
}

class ValidationFailure extends AppFailure {
  final Map<String, String> fields;
  const ValidationFailure(this.fields);
}

class RateLimitedFailure extends AppFailure {
  final Duration? retryAfter;
  const RateLimitedFailure([this.retryAfter]);
}

class ConflictFailure extends AppFailure {
  final Map<String, dynamic>? details;
  const ConflictFailure([this.details]);
}

class NotFoundFailure extends AppFailure {
  const NotFoundFailure();
}

class ServerFailure extends AppFailure {
  final String? requestId;
  const ServerFailure([this.requestId]);
}

class UnknownFailure extends AppFailure {
  const UnknownFailure();
}

/// Maps a Dio error to a typed [AppFailure]. Error body shape:
/// { error: { code, message, details, requestId } }
AppFailure mapToFailure(DioException e) {
  switch (e.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.connectionError:
      return const NetworkFailure();
    default:
  }
  final res = e.response;
  if (res == null) return const NetworkFailure();
  final status = res.statusCode ?? 0;
  String code = '';
  String? requestId;
  Map<String, dynamic>? details;
  final body = res.data;
  if (body is Map && body['error'] is Map) {
    final err = body['error'] as Map;
    code = (err['code'] ?? '').toString();
    requestId = err['requestId']?.toString();
    if (err['details'] is Map) {
      details = Map<String, dynamic>.from(err['details'] as Map);
    }
  }
  if (status >= 500) return ServerFailure(requestId);
  if (status == 401) return UnauthorizedFailure(code.isEmpty ? 'auth_invalid' : code);
  if (status == 429 || code == 'rate_limited') {
    final ra = int.tryParse(res.headers.value('retry-after') ?? '');
    return RateLimitedFailure(ra == null ? null : Duration(seconds: ra));
  }
  if (status == 403) return ForbiddenFailure(code, details);
  if (status == 404) return const NotFoundFailure();
  if (status == 409 || code == 'conflict') return ConflictFailure(details);
  if (status == 400 || status == 422 || code == 'validation_error') {
    final fields = <String, String>{};
    final list = details?['fields'] ?? details;
    if (list is Map) {
      list.forEach((k, v) => fields[k.toString()] = v.toString());
    }
    if (code.isNotEmpty && fields.isEmpty) fields['_code'] = code;
    return ValidationFailure(fields);
  }
  return const UnknownFailure();
}

/// Error code of a failure when it carries one (used for invite/otp errors).
String? failureCode(AppFailure f) => switch (f) {
      ForbiddenFailure(:final code) => code,
      UnauthorizedFailure(:final code) => code,
      ValidationFailure(:final fields) => fields['_code'],
      _ => null,
    };

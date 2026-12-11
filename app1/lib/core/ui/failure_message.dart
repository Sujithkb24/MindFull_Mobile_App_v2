import 'package:flutter/widgets.dart';

import '../l10n/strings.dart';
import '../network/failures.dart';

/// Calm, user-facing text for any [AppFailure]. Never exposes technical detail.
String failureMessage(BuildContext context, Object error) {
  if (error is! AppFailure) return context.tr('generic_error');
  switch (error) {
    case NetworkFailure():
      return context.tr('offline');
    case RateLimitedFailure():
      return context.tr('too_many');
    case ServerFailure():
      return context.tr('generic_error');
    case UnauthorizedFailure():
      return context.tr('please_sign_in');
    case ForbiddenFailure(:final code):
      return _byCode(context, code);
    case ValidationFailure(:final fields):
      return _byCode(context, fields['_code'] ?? '');
    default:
      return context.tr('generic_error');
  }
}

String _byCode(BuildContext context, String code) {
  const known = {
    'invite_invalid',
    'invite_expired',
    'invite_phone_mismatch',
    'otp_invalid',
    'otp_expired',
    'otp_rate_limited',
    'activity_tracking_not_allowed',
  };
  return known.contains(code) ? context.tr('err_$code') : context.tr('generic_error');
}

import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'app_event_log_privacy.dart';

class AppLog {
  AppLog._();

  static void d(String message, {String? tag}) {
    if (kDebugMode) {
      debugPrint(_format('DEBUG', tag, message));
    }
  }

  static void w(String message, {String? tag}) {
    if (kDebugMode) {
      debugPrint(_format('WARN', tag, message));
    }
  }

  static void e(String message, {String? tag, Object? error}) {
    if (kDebugMode) {
      final suffix = error != null ? ': $error' : '';
      debugPrint(_format('ERROR', tag, '$message$suffix'));
    }
  }

  static void failure(
    String action, {
    required Object error,
    required StackTrace stackTrace,
    String? errorDetail,
    Map<String, Object?> fields = const {},
  }) {
    debugPrint(
      jsonEncode({
        'timestampMs': DateTime.now().millisecondsSinceEpoch,
        'level': 'error',
        'action': action,
        ...fields,
        'errorType': error.runtimeType.toString(),
        if (errorDetail != null)
          'errorDetail': AppEventLogPrivacy.sanitizeErrorDetail(errorDetail),
        'stackTrace': stackTrace.toString(),
      }),
    );
  }

  static String _format(String level, String? tag, String message) {
    final prefix = tag != null ? '$level [$tag]' : level;
    return '$prefix $message';
  }
}

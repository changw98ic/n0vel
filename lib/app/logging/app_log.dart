import 'dart:convert';

import 'app_event_log_privacy.dart';
import 'app_log_sink.dart';

class AppLog {
  AppLog._();

  static void d(String message, {String? tag}) {
    assert(() {
      _write(_format('DEBUG', tag, message));
      return true;
    }());
  }

  static void w(String message, {String? tag}) {
    assert(() {
      _write(_format('WARN', tag, message));
      return true;
    }());
  }

  static void e(String message, {String? tag, Object? error}) {
    assert(() {
      final suffix = error != null ? ': $error' : '';
      _write(_format('ERROR', tag, '$message$suffix'));
      return true;
    }());
  }

  static void failure(
    String action, {
    required Object error,
    required StackTrace stackTrace,
    String? errorDetail,
    Map<String, Object?> fields = const {},
  }) {
    _write(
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

  static void _write(String message) {
    writeAppLogMessage(message);
  }
}

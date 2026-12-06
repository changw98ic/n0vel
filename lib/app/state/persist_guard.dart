import 'dart:async';
import 'dart:io';

import '../events/app_domain_events.dart';
import '../events/app_event_bus.dart';
import '../logging/app_log_io.dart';

/// Wraps a persistence operation with one retry and failure notification.
///
/// Use instead of raw `unawaited(_persist())` to ensure failed writes are
/// retried once (for transient I/O errors) and the user is notified when
/// persistence fails.
Future<void> safePersist(
  Future<void> Function() persistFn, {
  AppEventBus? eventBus,
  bool rethrowOnFailure = false,
  String? failureAction,
  String? projectId,
}) async {
  final Object failure;
  final StackTrace failureStackTrace;
  var attempts = 1;
  try {
    await persistFn();
    return;
  } on FileSystemException {
    try {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      attempts++;
      await persistFn();
      return;
    } catch (error, stackTrace) {
      failure = error;
      failureStackTrace = stackTrace;
    }
  } catch (error, stackTrace) {
    failure = error;
    failureStackTrace = stackTrace;
  }

  if (failureAction != null) {
    logStorageFailure(
      failureAction,
      error: failure,
      stackTrace: failureStackTrace,
      fields: {'attempts': attempts, 'projectId': ?projectId},
    );
  }
  _notifyFailure(eventBus);
  if (rethrowOnFailure) {
    Error.throwWithStackTrace(failure, failureStackTrace);
  }
}

void _notifyFailure(AppEventBus? eventBus) {
  try {
    eventBus?.publish(
      const NotificationRequestedEvent(
        title: '数据保存失败',
        message: '部分更改未能保存，请尝试重新操作。',
        severity: AppNoticeSeverity.error,
      ),
    );
  } on StateError {
    // Event bus may be disposed.
  }
}

import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import 'app_log.dart';

void logStorageFailure(
  String action, {
  required Object error,
  required StackTrace stackTrace,
  required Map<String, Object?> fields,
}) {
  final (errorCode, errorDetail) = switch (error) {
    SqliteException() => (error.extendedResultCode, error.message),
    FileSystemException() => (
      error.osError?.errorCode,
      error.osError?.message ?? error.message,
    ),
    _ => (null, null),
  };
  AppLog.failure(
    action,
    error: error,
    stackTrace: stackTrace,
    errorDetail: errorDetail,
    fields: {...fields, 'errorCode': ?errorCode},
  );
}

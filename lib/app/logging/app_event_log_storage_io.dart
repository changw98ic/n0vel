import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../state/app_authoring_storage_io_support.dart';
import '../state/storage_lock.dart';
import 'app_event_log_privacy.dart';
import 'app_event_log_storage.dart';
import 'app_event_log_types.dart';
import 'app_log_io.dart';

AppEventLogStorage createAppEventLogStorage({
  String? sqlitePath,
  Object? logsDirectory,
}) {
  return IoAppEventLogStorage(
    sqlitePath: sqlitePath,
    logsDirectory: logsDirectory is Directory
        ? logsDirectory
        : resolveTelemetryLogsDirectory(),
  );
}

/// Maximum size of a single JSONL file before rotation occurs.
const int _defaultMaxFileSizeBytes = 50 * 1024 * 1024; // 50 MB

class IoAppEventLogStorage
    implements
        AppEventLogStorage,
        AppEventLogMaintenance,
        AppEventLogStorageLifecycle {
  IoAppEventLogStorage({
    String? sqlitePath,
    Directory? logsDirectory,
    int maxFileSizeBytes = _defaultMaxFileSizeBytes,
  }) : _sqlitePath = sqlitePath ?? resolveTelemetryDbPath(),
       _logsDirectory = logsDirectory ?? resolveTelemetryLogsDirectory(),
       _maxFileSizeBytes = maxFileSizeBytes;

  final String _sqlitePath;
  final Directory _logsDirectory;
  final int _maxFileSizeBytes;
  static final _datedJsonlName = RegExp(
    r'^\d{4}-\d{2}-\d{2}(?:\.\d+)?\.jsonl$',
  );
  Future<void> _pendingWrite = Future<void>.value();

  // --- Lazy SQLite connection (Step 4) ---
  Database? _database;
  bool _schemaEnsured = false;

  Database _ensureDatabase() {
    var db = _database;
    if (db != null) {
      return db;
    }
    db = openTelemetryDatabase(_sqlitePath);
    _database = db;
    return db;
  }

  /// Callers should invoke this when the storage is no longer needed
  /// (e.g. on app shutdown) to release the SQLite connection.
  @override
  void dispose() {
    _database?.dispose();
    _database = null;
  }

  @override
  Future<void> flush() => _pendingWrite;

  // --- Public write API (unchanged) ---
  @override
  Future<void> write(AppEventLogEntry entry) =>
      _enqueueOperation(() => _writeBestEffort(entry));

  @override
  Future<void> clear() => _enqueueOperation(_clearSinks);

  Future<void> _enqueueOperation(Future<void> Function() operation) {
    final next = _pendingWrite
        .catchError((Object _) {})
        .then<void>(
          (_) => StorageLock().synchronized(
            _logsDirectory.absolute.path,
            operation,
          ),
        );
    _pendingWrite = next;
    return next;
  }

  Future<void> _clearSinks() async {
    final databaseFile = File(_sqlitePath);
    if (databaseFile.existsSync()) {
      final database = _ensureDatabase();
      _ensureSchema(database);
      database.execute('DELETE FROM app_event_log_entries');
      _schemaEnsured = true;
    }

    if (!await _logsDirectory.exists()) return;
    await for (final entity in _logsDirectory.list()) {
      if (entity is File && _isJsonlFile(entity.path)) {
        await entity.delete();
      }
    }
  }

  @override
  Future<void> pruneBefore(DateTime cutoff) =>
      _enqueueOperation(() => _pruneSinksBefore(cutoff));

  Future<void> _pruneSinksBefore(DateTime cutoff) async {
    final cutoffMs = cutoff.millisecondsSinceEpoch;
    final databaseFile = File(_sqlitePath);
    if (databaseFile.existsSync()) {
      final database = _ensureDatabase();
      _ensureSchema(database);
      database.execute(
        'DELETE FROM app_event_log_entries WHERE timestamp_ms < ?',
        [cutoffMs],
      );
      _schemaEnsured = true;
    }

    if (!await _logsDirectory.exists()) return;
    await for (final entity in _logsDirectory.list(followLinks: false)) {
      if (entity is File &&
          _datedJsonlName.hasMatch(entity.uri.pathSegments.last)) {
        await _pruneJsonlBefore(entity, cutoffMs);
      }
    }
  }

  Future<void> _pruneJsonlBefore(File file, int cutoffMs) async {
    Stream<String> lines() =>
        file.openRead().transform(utf8.decoder).transform(const LineSplitter());
    bool isExpired(String line) {
      if (jsonDecode(line) case {'timestampMs': final int timestamp}) {
        return timestamp < cutoffMs;
      }
      throw FormatException('invalid event log timestamp in ${file.path}');
    }

    if (!await lines().any(isExpired)) return;

    final staging = await _logsDirectory.createTemp('.prune-');
    try {
      final replacement = File('${staging.path}/retained');
      final output = await replacement.open(mode: FileMode.write);
      try {
        await for (final line in lines()) {
          if (!isExpired(line)) await output.writeString('$line\n');
        }
        await output.flush();
      } finally {
        await output.close();
      }
      if (await replacement.length() == 0) {
        await file.delete();
      } else {
        await replacement.rename(file.path);
      }
    } finally {
      await staging.delete(recursive: true);
    }
  }

  // --- Best-effort dual write ---
  Future<void> _writeBestEffort(AppEventLogEntry entry) async {
    try {
      _writeToSqlite(entry);
    } catch (error, stackTrace) {
      _logWriteFailure('sqlite', entry, error, stackTrace);
    }

    try {
      await _appendJsonl(entry);
    } catch (error, stackTrace) {
      _logWriteFailure('jsonl', entry, error, stackTrace);
    }
  }

  void _logWriteFailure(
    String sink,
    AppEventLogEntry entry,
    Object error,
    StackTrace stackTrace,
  ) {
    logStorageFailure(
      'event_log.write.failed',
      error: error,
      stackTrace: stackTrace,
      fields: {
        'sink': sink,
        'eventId': entry.eventId,
        'eventAction': entry.action,
        'eventStatus': entry.status.name,
        'eventErrorCode': entry.errorCode,
        'sessionId': entry.sessionId,
        'correlationId': entry.correlationId,
        'projectId': entry.projectId,
        'sceneId': entry.sceneId,
        ...AppEventLogPrivacy.diagnosticMetadata(entry.metadata),
      },
    );
  }

  // --- SQLite write with lazy connection (Step 4) ---
  void _writeToSqlite(AppEventLogEntry entry) {
    final database = _ensureDatabase();
    if (!_schemaEnsured) {
      _ensureSchema(database);
      _schemaEnsured = true;
    }
    database.execute(
      '''
      INSERT INTO app_event_log_entries (
        event_id,
        timestamp_ms,
        level,
        category,
        action,
        status,
        session_id,
        correlation_id,
        project_id,
        scene_id,
        message,
        error_code,
        error_detail,
        metadata_json
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      <Object?>[
        entry.eventId,
        entry.timestampMs,
        entry.level.name,
        appEventLogCategoryName(entry.category),
        entry.action,
        entry.status.name,
        entry.sessionId,
        entry.correlationId,
        entry.projectId,
        entry.sceneId,
        entry.message,
        entry.errorCode,
        entry.errorDetail,
        jsonEncode(entry.metadata),
      ],
    );
  }

  void _ensureSchema(Database database) {
    database.execute('''
      CREATE TABLE IF NOT EXISTS app_event_log_entries (
        event_id TEXT PRIMARY KEY,
        timestamp_ms INTEGER NOT NULL,
        level TEXT NOT NULL,
        category TEXT NOT NULL,
        action TEXT NOT NULL,
        status TEXT NOT NULL,
        session_id TEXT NOT NULL,
        correlation_id TEXT,
        project_id TEXT,
        scene_id TEXT,
        message TEXT NOT NULL,
        error_code TEXT,
        error_detail TEXT,
        metadata_json TEXT NOT NULL
      )
      ''');
    database.execute(
      'CREATE INDEX IF NOT EXISTS idx_app_event_log_entries_timestamp ON app_event_log_entries (timestamp_ms DESC)',
    );
    database.execute(
      'CREATE INDEX IF NOT EXISTS idx_app_event_log_entries_category_action_time ON app_event_log_entries (category, action, timestamp_ms DESC)',
    );
    database.execute(
      'CREATE INDEX IF NOT EXISTS idx_app_event_log_entries_correlation ON app_event_log_entries (correlation_id)',
    );
    database.execute(
      'CREATE INDEX IF NOT EXISTS idx_app_event_log_entries_project_scene_time ON app_event_log_entries (project_id, scene_id, timestamp_ms DESC)',
    );
  }

  // --- JSONL append ---
  Future<void> _appendJsonl(AppEventLogEntry entry) async {
    await _logsDirectory.create(recursive: true);
    final fileName = _dailyFileName(entry.timestampMs);
    final file = File('${_logsDirectory.path}/$fileName');

    // Rotate if file exceeds size limit (Step 3).
    await _rotateIfNeeded(file, fileName);

    await file.writeAsString(
      '${jsonEncode(entry.toJson())}\n',
      mode: FileMode.append,
      flush: true,
    );
  }

  // --- JSONL file rotation (Step 3) ---
  Future<void> _rotateIfNeeded(File file, String baseName) async {
    if (!await file.exists()) return;
    final stat = await file.stat();
    if (stat.size < _maxFileSizeBytes) return;

    // Find next available rotation suffix: .1.jsonl, .2.jsonl, ...
    var suffix = 1;
    while (true) {
      final rotatedName = baseName.replaceFirst('.jsonl', '.$suffix.jsonl');
      final rotatedFile = File('${_logsDirectory.path}/$rotatedName');
      if (!await rotatedFile.exists()) {
        await file.rename(rotatedFile.path);
        return;
      }
      suffix++;
    }
  }

  /// Manually rotate all JSONL files that exceed the size limit.
  /// Safe to call at any time (e.g. on app startup or maintenance).
  Future<void> rotateLogFiles() => _enqueueOperation(_rotateLogFiles);

  Future<void> _rotateLogFiles() async {
    if (!await _logsDirectory.exists()) return;
    await for (final entity in _logsDirectory.list()) {
      if (entity is! File) continue;
      if (!entity.path.endsWith('.jsonl')) continue;
      // Skip already-rotated files (e.g. 2025-01-01.1.jsonl).
      final baseName = entity.uri.pathSegments.last;
      if (_isRotatedName(baseName)) continue;
      final stat = await entity.stat();
      if (stat.size >= _maxFileSizeBytes) {
        await _rotateIfNeeded(entity, baseName);
      }
    }
  }

  bool _isRotatedName(String name) {
    // Rotated names look like: 2025-01-01.1.jsonl
    final dotPattern = RegExp(r'\.\d+\.jsonl$');
    return dotPattern.hasMatch(name);
  }

  bool _isJsonlFile(String path) => path.endsWith('.jsonl');

  String _dailyFileName(int timestampMs) {
    final date = DateTime.fromMillisecondsSinceEpoch(timestampMs);
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day.jsonl';
  }
}

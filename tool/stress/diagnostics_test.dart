import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/logging/app_event_log.dart';
import 'package:novel_writer/app/logging/app_event_log_storage.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('LOG-01 retention preserves recent events on the cutoff day', () async {
    final directory = await Directory.systemTemp.createTemp(
      'n0vel-log-stress-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final dbPath = '${directory.path}/telemetry.db';
    final logDirectory = Directory('${directory.path}/logs');
    final log = AppEventLog(
      storage: createTestAppEventLogStorage(
        sqlitePath: dbPath,
        logsDirectory: logDirectory,
      ),
    );
    addTearDown(log.dispose);
    final cutoff = DateTime(2026, 1, 15, 12);
    Future<void> write(String id, DateTime time) => log.write(
      AppEventLogEntry(
        eventId: id,
        timestampMs: time.millisecondsSinceEpoch,
        level: AppEventLogLevel.info,
        category: AppEventLogCategory.app,
        action: 'stress.retention',
        status: AppEventLogStatus.succeeded,
        sessionId: 'stress',
        message: 'Synthetic diagnostic event.',
      ),
    );

    await Future.wait([
      write('old', cutoff.subtract(const Duration(hours: 1))),
      write('recent', cutoff.add(const Duration(hours: 1))),
      write('next-day', cutoff.add(const Duration(days: 1))),
    ]);
    await log.pruneStoredEventsBefore(cutoff);
    await log.flushPersistence();

    final db = sqlite3.open(dbPath);
    addTearDown(db.dispose);
    final databaseIds = db
        .select('SELECT event_id FROM app_event_log_entries')
        .map((row) => row['event_id']);
    expect(databaseIds, unorderedEquals(['recent', 'next-day']));

    final fileIds = <String>[];
    await for (final file in logDirectory.list()) {
      if (file is File && file.path.endsWith('.jsonl')) {
        for (final line in await file.readAsLines()) {
          final event = jsonDecode(line) as Map<String, Object?>;
          fileIds.add(event['eventId']! as String);
        }
      }
    }
    expect(
      fileIds,
      unorderedEquals(databaseIds),
      reason: 'Both diagnostics sinks use the same retention cutoff.',
    );
  });
}

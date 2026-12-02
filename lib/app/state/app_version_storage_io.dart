import 'package:sqlite3/sqlite3.dart' as sqlite3;

import 'app_authoring_storage_io_support.dart';
import 'app_version_storage.dart';
import 'app_version_store.dart';

class SqliteAppVersionStorage implements AppVersionStorage {
  SqliteAppVersionStorage({String? dbPath})
    : _dbPath = dbPath ?? resolveAuthoringDbPath();

  final String _dbPath;

  @override
  Future<Map<String, Object?>?> load({required String projectId}) async {
    final database = _openDatabase();
    try {
      final rows = database.select(
        '''
        SELECT label, content, updated_at_ms, kind, content_hash
        FROM version_entries
        WHERE project_id = ?
        ORDER BY sequence_no ASC
        ''',
        [projectId],
      );
      if (rows.isEmpty) {
        return null;
      }
      return {
        'entries': [
          for (final row in rows)
            {
              'label': row['label'] as String,
              'content': row['content'] as String,
              'createdAtMs': row['updated_at_ms'] as int,
              'kind': row['kind'] as String,
              'contentHash': row['content_hash'] as String,
            },
        ],
      };
    } finally {
      database.dispose();
    }
  }

  @override
  Future<void> save(
    Map<String, Object?> data, {
    required String projectId,
  }) async {
    final database = _openDatabase();
    try {
      final entries = (data['entries'] as List<Object?>?) ?? const [];
      runInTransaction(database, () {
        database.execute('DELETE FROM version_entries WHERE project_id = ?', [
          projectId,
        ]);
        final stmt = database.prepare('''
          INSERT INTO version_entries (
            project_id, sequence_no, label, content, updated_at_ms, kind,
            content_hash
          ) VALUES (?, ?, ?, ?, ?, ?, ?)
          ''');
        try {
          final now = DateTime.now().millisecondsSinceEpoch;
          for (var index = 0; index < entries.length; index++) {
            final entry = entries[index];
            if (entry is! Map) {
              continue;
            }
            final content = entry['content']?.toString() ?? '';
            final createdAtMs = entry['createdAtMs'] as int? ?? 0;
            final hash = entry['contentHash'];
            stmt.execute([
              projectId,
              index,
              entry['label']?.toString() ?? '',
              content,
              createdAtMs > 0 ? createdAtMs : now,
              VersionSnapshotKind.fromWireValue(entry['kind']).wireValue,
              hash is String && hash.isNotEmpty
                  ? hash
                  : VersionEntry.hashContent(content),
            ]);
          }
        } finally {
          stmt.dispose();
        }
      });
    } finally {
      database.dispose();
    }
  }

  @override
  Future<void> clear({String? projectId}) async {
    final database = _openDatabase();
    try {
      if (projectId == null) {
        database.execute('DELETE FROM version_entries');
      } else {
        database.execute('DELETE FROM version_entries WHERE project_id = ?', [
          projectId,
        ]);
      }
    } finally {
      database.dispose();
    }
  }

  @override
  Future<void> clearProject(String projectId) async {
    final database = _openDatabase();
    try {
      database.execute(
        'DELETE FROM version_entries WHERE project_id = ? OR project_id LIKE ?',
        [projectId, '$projectId::%'],
      );
    } finally {
      database.dispose();
    }
  }

  sqlite3.Database _openDatabase() =>
      openAuthoringDatabase(_dbPath, verifyIntegrity: false);
}

AppVersionStorage createAppVersionStorage() => SqliteAppVersionStorage();

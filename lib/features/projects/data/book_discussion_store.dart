import 'dart:convert';
import 'dart:math';

import 'package:sqlite3/sqlite3.dart';

import '../../../app/state/app_store_listenable.dart';
import '../../../app/state/sqlite_write_coordinator.dart';
import '../../workbench/data/workbench_ai_controller.dart';

class BookDiscussion {
  BookDiscussion({
    required this.id,
    required List<EditorialChatMessage> history,
    required this.input,
    this.proposalJson,
    this.proposalTitle,
    required this.updatedAtMs,
  }) : history = List.unmodifiable(history);

  final String id;
  final List<EditorialChatMessage> history;
  final String input;
  final String? proposalJson;
  final String? proposalTitle;
  final int updatedAtMs;

  static String newId() {
    final random = Random.secure();
    return base64Url.encode(List.generate(16, (_) => random.nextInt(256)));
  }

  String get title {
    if (proposalTitle case final title?) return title;
    final idea =
        history.where((turn) => turn.isUser).firstOrNull?.text ?? input;
    return idea.trim().isEmpty ? '未命名讨论' : idea.trim().split('\n').first;
  }
}

class BookDiscussionStore extends AppStoreListenable {
  BookDiscussionStore(this._db)
    : _writes = SqliteWriteCoordinator.forDatabase(_db);

  final Database _db;
  final SqliteWriteCoordinator _writes;
  Future<void> _pending = Future.value();

  List<String> ids() => [
    for (final row in _db.select('SELECT id FROM book_discussions'))
      row['id'] as String,
  ];

  List<BookDiscussion> list() {
    final rows = _db.select('''
      SELECT id, history_json, input, proposal_json, proposal_title, updated_at_ms
      FROM book_discussions ORDER BY updated_at_ms DESC, rowid DESC
    ''');
    return [
      for (final row in rows)
        BookDiscussion(
          id: row['id'] as String,
          history: [
            for (final message
                in jsonDecode(row['history_json'] as String) as List)
              EditorialChatMessage(
                isUser: message['isUser'] as bool,
                text: message['text'] as String,
              ),
          ],
          input: row['input'] as String,
          proposalJson: row['proposal_json'] as String?,
          proposalTitle: row['proposal_title'] as String?,
          updatedAtMs: row['updated_at_ms'] as int,
        ),
    ];
  }

  Future<void> save(BookDiscussion discussion) =>
      _pending = _writes.synchronized((_) {
        _db.execute(
          '''
          INSERT INTO book_discussions (id, history_json, input, proposal_json, proposal_title, updated_at_ms)
          VALUES (?, ?, ?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET history_json=excluded.history_json,
            input=excluded.input, proposal_json=excluded.proposal_json,
            proposal_title=excluded.proposal_title, updated_at_ms=excluded.updated_at_ms
        ''',
          [
            discussion.id,
            jsonEncode([
              for (final turn in discussion.history)
                {'isUser': turn.isUser, 'text': turn.text},
            ]),
            discussion.input,
            discussion.proposalJson,
            discussion.proposalTitle,
            discussion.updatedAtMs,
          ],
        );
      });

  Future<void> remove(String id) => _pending = _writes.synchronized((_) {
    _db.execute('DELETE FROM book_discussions WHERE id = ?', [id]);
  });

  @override
  Future<void> flushPersistence() => _pending;

  @override
  Future<void> quiescePersistence() => _pending;
}

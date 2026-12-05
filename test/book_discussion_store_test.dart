import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/state/app_authoring_storage_io_support.dart';
import 'package:novel_writer/app/state/authoring_db_schema.dart';
import 'package:novel_writer/app/state/db_schema_manager.dart';
import 'package:novel_writer/features/projects/data/book_discussion_store.dart';
import 'package:novel_writer/features/workbench/data/workbench_ai_controller.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test(
    'upgrades an existing book library and reopens separate discussions',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'novel-book-discussions-',
      );
      addTearDown(() => temp.delete(recursive: true));
      final path = '${temp.path}/authoring.db';
      ensureLinuxSqlite3Loaded();
      final old = sqlite3.open(path);
      DatabaseSchemaManager(
        migrations: authoringSchemaMigrations
            .where((m) => m.version <= 31)
            .toList(),
      ).ensureSchema(old);
      old.execute(
        'INSERT INTO draft_documents (project_id, text_body, updated_at_ms) VALUES (?, ?, ?)',
        ['old::chapter', '原有手稿', 123],
      );
      old.dispose();

      final db = openAuthoringDatabase(path);
      final store = BookDiscussionStore(db);
      expect(store.list(), isEmpty);
      expect(
        db.select('SELECT text_body FROM draft_documents').single['text_body'],
        '原有手稿',
      );
      final first = BookDiscussion.newId();
      final other = BookDiscussion.newId();
      const proposal = '{"title":"潮声"}';
      final writes = [
        store.save(
          BookDiscussion(
            id: first,
            history: const [],
            input: '未发送',
            updatedAtMs: 1,
          ),
        ),
        store.save(
          BookDiscussion(
            id: other,
            history: const [],
            input: '另一本书',
            updatedAtMs: 2,
          ),
        ),
        store.save(
          BookDiscussion(
            id: first,
            history: const [
              EditorialChatMessage(isUser: true, text: '我想写海'),
              EditorialChatMessage(isUser: false, text: '故事从哪片海开始？'),
            ],
            input: '最后的修改',
            proposalJson: proposal,
            proposalTitle: '潮声',
            updatedAtMs: 3,
          ),
        ),
      ];
      await store.flushPersistence();
      await Future.wait(writes);
      db.dispose();

      final reopened = openAuthoringDatabase(path);
      addTearDown(reopened.dispose);
      final restored = BookDiscussionStore(reopened);
      final sessions = restored.list();
      expect(sessions.map((s) => s.id), [first, other]);
      final selected = sessions.first;
      expect(selected.title, '潮声');
      expect(selected.input, '最后的修改');
      expect(selected.proposalJson, proposal);
      expect(selected.history.map((m) => (m.isUser, m.text)), [
        (true, '我想写海'),
        (false, '故事从哪片海开始？'),
      ]);
      await restored.remove(first);
      expect(restored.list().single.input, '另一本书');
    },
  );
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/state/app_authoring_storage_io_support.dart';
import 'package:novel_writer/app/state/app_draft_storage_io.dart';
import 'package:novel_writer/app/state/authoring_legacy_migrations.dart';
import 'package:novel_writer/app/state/fulltext_search_service.dart';
import 'package:novel_writer/app/state/fulltext_search_storage.dart';
import 'package:novel_writer/app/state/workspace_storage_schema.dart';
import 'package:sqlite3/sqlite3.dart';

import 'test_support/authoring_search_fixture.dart';

void main() {
  group('FulltextSearchStorage', () {
    late Database db;
    late FulltextSearchStorage storage;

    setUp(() {
      db = openSearchFixtureDatabase();
      storage = FulltextSearchStorage.authoring(db: db);
    });

    tearDown(() {
      db.dispose();
    });

    test('索引和搜索基本英文内容', () async {
      seedSearchScene(
        db,
        'proj-1',
        1,
        'The ancient key was hidden in the black tower.',
        sceneTitle: '主角登场',
        chapterLabel: '第一章 开端',
        characterNames: ['刘锡'],
      );

      final result = await storage.search(
        projectId: 'proj-1',
        query: 'ancient key',
      );

      expect(result.rows, hasLength(1));
      expect(result.rows.first.sceneId, 'scene-1');
      expect(result.rows.first.snippet, contains('<mark>'));
      expect(result.totalCount, 1);
    });

    test('搜索中文内容（CJK 回退）', () async {
      seedSearchScene(
        db,
        'proj-1',
        1,
        '黑塔隐藏在深山之中，蕴含神秘力量。刘锡决定前往调查。',
        sceneId: 'scene-cjk',
        sceneTitle: '黑塔之谜',
        chapterLabel: '第一章 开端',
        characterNames: ['刘锡', '柳絮'],
      );

      final result = await storage.search(projectId: 'proj-1', query: '黑塔神秘');

      expect(result.rows, isNotEmpty);
      expect(result.rows.first.sceneId, 'scene-cjk');
      expect(result.rows.first.snippet, contains('<mark>'));
    });

    test('按角色名过滤', () async {
      seedSearchScene(
        db,
        'proj-1',
        1,
        '刘锡在黑塔中发现了古老的钥匙。',
        sceneId: 'scene-a',
        sceneTitle: '场景A',
        characterNames: ['刘锡'],
      );
      seedSearchScene(
        db,
        'proj-1',
        2,
        '柳絮在森林中遇到了神秘的老人。',
        sceneId: 'scene-b',
        sceneTitle: '场景B',
        characterNames: ['柳絮'],
      );

      // 搜索"黑塔"并过滤角色为"刘锡"
      final result = await storage.search(
        projectId: 'proj-1',
        query: '黑塔',
        characterFilter: '刘锡',
      );

      expect(result.rows, hasLength(1));
      expect(result.rows.first.sceneId, 'scene-a');
    });

    test('按章节范围过滤', () async {
      // 索引 5 个章节
      for (var i = 1; i <= 5; i++) {
        seedSearchScene(db, 'proj-1', i, '这是第$i章的内容，包含秘密线索。');
      }

      // 搜索第 2-4 章
      final result = await storage.search(
        projectId: 'proj-1',
        query: '秘密',
        chapterRangeStart: 2,
        chapterRangeEnd: 4,
      );

      expect(result.rows, hasLength(3));
      for (final row in result.rows) {
        expect(row.chapterIndex, inInclusiveRange(2, 4));
      }
    });

    test('分页功能', () async {
      // 索引 25 条数据（使用英文以确保 FTS5 分词正常工作）
      for (var i = 1; i <= 25; i++) {
        seedSearchScene(
          db,
          'proj-1',
          i,
          'The secret clue appears in paragraph $i of the story.',
        );
      }

      // 第一页
      final page0 = await storage.search(
        projectId: 'proj-1',
        query: 'secret clue',
        offset: 0,
        limit: 10,
      );
      expect(page0.rows, hasLength(10));
      expect(page0.totalCount, 25);
      expect(page0.page, 0);
      expect(page0.totalPages, 3);
      expect(page0.hasNextPage, isTrue);
      expect(page0.hasPreviousPage, isFalse);

      // 第二页
      final page1 = await storage.search(
        projectId: 'proj-1',
        query: 'secret clue',
        offset: 10,
        limit: 10,
      );
      expect(page1.rows, hasLength(10));
      expect(page1.page, 1);

      // 最后一页
      final page2 = await storage.search(
        projectId: 'proj-1',
        query: 'secret clue',
        offset: 20,
        limit: 10,
      );
      expect(page2.rows, hasLength(5));
      expect(page2.page, 2);
      expect(page2.hasNextPage, isFalse);
      expect(page2.hasPreviousPage, isTrue);
    });

    test('项目隔离：不同项目互不影响', () async {
      seedSearchScene(db, 'proj-1', 1, '项目一的秘密内容。');
      seedSearchScene(
        db,
        'proj-2',
        1,
        '项目二的秘密内容。',
        sceneId: 'scene-2',
        sceneTitle: '场景2',
      );

      final result = await storage.search(projectId: 'proj-1', query: '秘密');
      expect(result.rows, hasLength(1));
      expect(result.rows.first.sceneId, 'scene-1');
    });

    test('更新索引后搜索到新内容', () async {
      seedSearchScene(db, 'proj-1', 1, '原始内容包含古老符号。');

      expect(
        (await storage.search(projectId: 'proj-1', query: '古老符号')).totalCount,
        1,
      );
      // 更新内容
      db.execute(
        'UPDATE draft_documents SET text_body = ? WHERE project_id = ?',
        ['更新后的内容包含新发现的线索。', 'proj-1::scene-1'],
      );

      // 旧关键词不再匹配
      final oldResult = await storage.search(
        projectId: 'proj-1',
        query: '古老符号',
      );
      expect(oldResult.rows, isEmpty);

      // 新关键词匹配
      final newResult = await storage.search(projectId: 'proj-1', query: '新发现');
      expect(newResult.rows, hasLength(1));
    });

    test('删除场景索引', () async {
      seedSearchScene(db, 'proj-1', 1, '将被删除的内容。');

      final before = await storage.search(projectId: 'proj-1', query: '删除');
      expect(before.rows, hasLength(1));
      db.execute(
        'DELETE FROM workspace_scenes WHERE project_id = ? AND id = ?',
        ['proj-1', 'scene-1'],
      );

      final result = await storage.search(projectId: 'proj-1', query: '删除');
      expect(result.rows, isEmpty);
    });

    test('清空项目索引', () async {
      for (var i = 1; i <= 3; i++) {
        seedSearchScene(db, 'proj-1', i, '第$i章的测试内容。');
      }

      final before = await storage.search(projectId: 'proj-1', query: '测试');
      expect(before.rows, hasLength(3));
      db.execute('DELETE FROM workspace_scenes WHERE project_id = ?', [
        'proj-1',
      ]);

      final result = await storage.search(projectId: 'proj-1', query: '测试');
      expect(result.rows, isEmpty);
    });

    test('indexedChapterRange 返回正确范围', () async {
      for (var i = 3; i <= 8; i++) {
        seedSearchScene(db, 'proj-1', i, '内容$i');
      }

      final range = await storage.indexedChapterRange('proj-1');
      expect(range, isNotNull);
      expect(range!.$1, 3);
      expect(range.$2, 8);
    });

    test('indexedCharacterNames 返回去重角色列表', () async {
      seedSearchScene(db, 'proj-1', 1, '内容1', characterNames: ['刘锡', '柳絮']);
      seedSearchScene(db, 'proj-1', 2, '内容2', characterNames: ['刘锡', '张三']);

      final names = await storage.indexedCharacterNames('proj-1');
      expect(names, containsAll(['刘锡', '柳絮', '张三']));
      expect(names.length, 3); // 去重
    });

    test('空查询返回空结果', () async {
      seedSearchScene(db, 'proj-1', 1, '内容');

      final result = await storage.search(projectId: 'proj-1', query: '');
      expect(result.rows, isEmpty);
      expect(result.totalCount, 0);
    });
  });

  group('FulltextSearchService', () {
    late Database db;
    late FulltextSearchService service;

    setUp(() {
      db = openSearchFixtureDatabase();
      service = FulltextSearchService.authoring(db: db);
    });

    tearDown(() {
      db.dispose();
    });

    test('新增场景可通过生产搜索服务找到', () async {
      seedSearchScene(db, 'proj-1', 1, '刘锡在黑暗中发现了线索。', characterNames: ['刘锡']);

      final result = await service.search(projectId: 'proj-1', query: '线索');
      expect(result.rows, hasLength(1));
    });

    test('新增场景和草稿后搜索到完整的项目内容', () async {
      for (var i = 1; i <= 5; i++) {
        seedSearchScene(db, 'proj-1', i, '第$i章的冒险故事。');
      }

      final result = await service.search(projectId: 'proj-1', query: '冒险');
      expect(result.rows, hasLength(5));
    });

    test('项目索引刷新失败保留完整的旧索引', () async {
      seedSearchScene(
        db,
        'proj-1',
        1,
        'The lantern stayed lit.',
        sceneId: 'old',
      );
      final before = await service.search(
        projectId: 'proj-1',
        query: 'lantern',
      );
      expect(before.rows.map((row) => row.sceneId), ['old']);

      db.execute("DELETE FROM workspace_scenes WHERE project_id = 'proj-1'");
      seedSearchScene(
        db,
        'proj-1',
        2,
        'The lighthouse stood on the shore.',
        sceneId: 'next',
      );
      seedSearchScene(
        db,
        'proj-1',
        3,
        'The lighthouse lit the shore.',
        sceneId: 'rejected',
      );
      db.execute('''
        CREATE TRIGGER fail_search_replacement
        BEFORE INSERT ON fulltext_chapter_contents
        WHEN NEW.scene_id = 'rejected'
        BEGIN
          SELECT RAISE(ABORT, 'index write failed');
        END
      ''');

      await expectLater(
        service.search(projectId: 'proj-1', query: 'lighthouse'),
        throwsA(isA<SqliteException>()),
      );

      final rows = db.select(
        'SELECT scene_id FROM fulltext_chapter_contents WHERE project_id = ?',
        ['proj-1'],
      );
      expect(rows.map((row) => row['scene_id']), ['old']);

      db.execute('DROP TRIGGER fail_search_replacement');
      final old = await service.search(projectId: 'proj-1', query: 'lantern');
      final refreshed = await service.search(
        projectId: 'proj-1',
        query: 'lighthouse',
      );
      expect(old.rows, isEmpty);
      expect(
        refreshed.rows.map((row) => row.sceneId),
        unorderedEquals(['next', 'rejected']),
      );
    });

    test('搜索排序：按章节升序', () async {
      // 索引不同章节，内容相同以保证相关度一致
      for (var i = 1; i <= 5; i++) {
        seedSearchScene(db, 'proj-1', i, '秘密出现在每个角落。');
      }

      final result = await service.search(
        projectId: 'proj-1',
        query: '秘密',
        sortOrder: FulltextSortOrder.chapterAsc,
      );

      expect(result.rows, hasLength(5));
      // 验证升序排列
      for (var i = 0; i < result.rows.length - 1; i++) {
        expect(
          result.rows[i].chapterIndex,
          lessThanOrEqualTo(result.rows[i + 1].chapterIndex),
        );
      }
    });

    test('搜索排序：按章节降序', () async {
      for (var i = 1; i <= 5; i++) {
        seedSearchScene(db, 'proj-1', i, '线索隐藏在每一章。');
      }

      final result = await service.search(
        projectId: 'proj-1',
        query: '线索',
        sortOrder: FulltextSortOrder.chapterDesc,
      );

      expect(result.rows, hasLength(5));
      for (var i = 0; i < result.rows.length - 1; i++) {
        expect(
          result.rows[i].chapterIndex,
          greaterThanOrEqualTo(result.rows[i + 1].chapterIndex),
        );
      }
    });

    test('分页搜索', () async {
      for (var i = 1; i <= 30; i++) {
        seedSearchScene(db, 'proj-1', i, '关键线索在第$i段中。');
      }

      final page0 = await service.search(
        projectId: 'proj-1',
        query: '线索',
        page: 0,
        pageSize: 10,
      );
      expect(page0.rows, hasLength(10));
      expect(page0.totalCount, 30);
      expect(page0.hasNextPage, isTrue);
    });

    test('删除场景后搜索服务移除索引', () async {
      seedSearchScene(db, 'proj-1', 1, '将被删除的冒险。');

      final before = await service.search(projectId: 'proj-1', query: '冒险');
      expect(before.rows, hasLength(1));
      db.execute(
        'DELETE FROM workspace_scenes WHERE project_id = ? AND id = ?',
        ['proj-1', 'scene-1'],
      );

      final result = await service.search(projectId: 'proj-1', query: '冒险');
      expect(result.rows, isEmpty);
    });
  });

  group('性能测试：100章 × 3000字', () {
    late Database db;
    late FulltextSearchStorage storage;

    setUp(() {
      db = openSearchFixtureDatabase();
      storage = FulltextSearchStorage.authoring(db: db);
    });

    tearDown(() {
      db.dispose();
    });

    test('100章数据量下搜索在1秒内返回', () async {
      // 生成 100 章，每章 3000 字
      final stopwatch = Stopwatch()..start();

      for (var ch = 1; ch <= 100; ch++) {
        final content = StringBuffer();
        for (var p = 0; p < 30; p++) {
          content.write('第$ch章第${p + 1}段落。');
          content.write('这是一段关于古代遗迹的描述，蕴含着深邃的智慧。');
          content.write('主角刘锡在黑暗中前行，寻找失落的文明线索。');
          content.write('黑塔的秘密等待着勇敢的探索者去揭开。');
        }
        seedSearchScene(
          db,
          'proj-perf',
          ch,
          content.toString(),
          chapterLabel: '第$ch章 冒险之旅',
          characterNames: ['刘锡', '柳絮'],
        );
      }

      stopwatch.stop();

      // 搜索
      final searchStopwatch = Stopwatch()..start();
      final result = await storage.search(
        projectId: 'proj-perf',
        query: '古代遗迹 黑塔',
      );
      searchStopwatch.stop();

      expect(result.rows, isNotEmpty);
      // 搜索应在 1 秒内完成
      expect(searchStopwatch.elapsedMilliseconds, lessThan(1000));
    });
  });

  group('FulltextSearchStorage.authoring 同步与伏笔索引', () {
    test('草稿落盘即同步全文索引，元数据接口自动同步，且支持搜索结构化伏笔与 CJK 标题', () async {
      final tempDir = Directory.systemTemp.createTempSync('n0vel_ft_auth_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final dbPath = '${tempDir.path}/authoring.db';

      withAuthoringDb(dbPath, (db) {
        WorkspaceSchema.ensureSchema(db);
        db.execute(
          '''
            INSERT INTO workspace_scenes
              (scope_key, project_id, position_no, id, chapter_label, title, summary)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            ''',
          [legacyScopeKey, 'proj-a', 0, 'scene-1', '第 1 章 潮汐余音', '旧港码头', ''],
        );
        db.execute(
          '''
            INSERT INTO workspace_characters
              (scope_key, project_id, position_no, name, role, note, need_text, summary, linked_scene_ids)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            ''',
          [
            legacyScopeKey,
            'proj-a',
            0,
            '林默',
            '主角',
            '',
            '',
            '',
            jsonEncode(['scene-1']),
          ],
        );
        db.execute(
          '''
            INSERT INTO story_arc_states (project_id, state_json, updated_at_ms)
            VALUES (?, ?, ?)
            ''',
          [
            'proj-a',
            jsonEncode({
              'projectId': 'proj-a',
              'narrativeArcState': {
                'pendingForeshadowing': [
                  {
                    'id': 'fs-1',
                    'hint': '银质怀表缺了秒针',
                    'plantedInScene': '第 1 章/scene-1',
                    'plannedPayoff': '林默在钟楼暗格找到失落秒针',
                    'resolvedInScene': null,
                    'urgency': 1,
                  },
                ],
              },
            }),
            1000,
          ],
        );
      });

      final draftStorage = SqliteAppDraftStorage(dbPath: dbPath);
      await draftStorage.save({
        'text': '石阶潮湿，港口雾气未散。',
      }, projectId: 'proj-a::scene-1');

      final rawRows = withAuthoringDb(
        dbPath,
        (db) => db.select(
          'SELECT COUNT(*) AS cnt FROM fulltext_chapter_contents WHERE project_id = ?',
          ['proj-a'],
        ),
      );
      expect(rawRows.first['cnt'], 1);

      final db = sqlite3.open(dbPath);
      addTearDown(db.dispose);
      final service = FulltextSearchService.authoring(db: db);

      final range = await service.indexedChapterRange('proj-a');
      expect(range, (1, 1));
      final names = await service.indexedCharacterNames('proj-a');
      expect(names, ['林默']);

      final draftHit = await service.search(projectId: 'proj-a', query: '港口雾气');
      expect(draftHit.rows, hasLength(1));
      expect(draftHit.rows.first.sceneId, 'scene-1');

      final titleHit = await service.search(projectId: 'proj-a', query: '旧港码头');
      expect(titleHit.rows, hasLength(1));
      expect(titleHit.rows.first.score, greaterThan(0));

      for (final query in ['潮汐余音', '林默']) {
        final metadataHit = await service.search(
          projectId: 'proj-a',
          query: query,
        );
        expect(metadataHit.rows.map((row) => row.sceneTitle), contains('旧港码头'));
      }

      final foreshadowHit = await service.search(
        projectId: 'proj-a',
        query: '银质怀表',
      );
      expect(foreshadowHit.rows, hasLength(1));
      expect(foreshadowHit.rows.first.sceneId, 'scene-1');
      expect(foreshadowHit.rows.first.sceneTitle, contains('伏笔'));
      expect(foreshadowHit.rows.first.chapterIndex, 1);

      final payoffHit = await service.search(
        projectId: 'proj-a',
        query: '钟楼暗格',
      );
      expect(payoffHit.rows, hasLength(1));
      expect(payoffHit.rows.first.sceneId, 'scene-1');
      expect(foreshadowHit.rows.first.snippet, contains('回收计划：林默在钟楼暗格找到失落秒针'));
    });

    test('伏笔摘要把预计回收场景显示为章节和场景编号', () async {
      final db = openSearchFixtureDatabase();
      addTearDown(db.dispose);
      seedSearchScene(db, 'proj-a', 1, '海风吹进窗户。');
      seedSearchScene(
        db,
        'proj-a',
        2,
        '主角推开房门。',
        chapterLabel: '第 2 章 / 场景 01',
        sceneId: 'scene-payoff',
      );
      db.execute(
        'INSERT INTO story_arc_states (project_id, state_json, updated_at_ms) VALUES (?, ?, ?)',
        [
          'proj-a',
          jsonEncode({
            'narrativeArcState': {
              'pendingForeshadowing': [
                for (final (i, reference) in [
                  'scene-payoff',
                  '第 2 章/scene-payoff',
                ].indexed)
                  {
                    'id': 'clue-$i',
                    'hint': '袖扣背面刻有名字',
                    'plantedInScene': 'scene-1',
                    'plannedPayoff': reference,
                  },
              ],
            },
          }),
          1,
        ],
      );
      final service = FulltextSearchService.authoring(db: db);
      final result = await service.search(projectId: 'proj-a', query: '袖扣');

      expect(result.rows, hasLength(2));
      for (final row in result.rows) {
        expect(row.sceneId, 'scene-1');
        expect(row.snippet, contains('回收计划：第 2 章 / 场景 01'));
        expect(row.snippet, isNot(contains('scene-payoff')));
      }
    });
  });
}

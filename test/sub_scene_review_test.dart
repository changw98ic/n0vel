import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/state/app_workspace_storage.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/features/workbench/data/sub_scene_storage.dart';
import 'package:novel_writer/features/workbench/data/sub_scene_storage_io.dart';
import 'package:novel_writer/features/workbench/data/sub_scene_store.dart';
import 'package:novel_writer/features/workbench/domain/chapter_sub_scene_models.dart';
import 'package:novel_writer/features/workbench/domain/review_anchor.dart';

void main() {
  const sceneScopeId = 'book::scene';
  const text = '第一场：铁网两边传消息。\n\n第二场：街坊试着挂顶灯。';

  test('in-memory sub-scenes follow the active workspace scene', () async {
    final workspace = AppWorkspaceStore(storage: InMemoryAppWorkspaceStorage());
    addTearDown(workspace.dispose);
    final original = workspace.createProject();
    final store = SubSceneStore(
      storage: InMemorySubSceneStorage(),
      workspaceStore: workspace,
    );
    addTearDown(store.dispose);
    final first = await store.addSubScene(
      title: '第一场',
      documentText: text,
      startOffset: 0,
      endOffset: 10,
    );
    await store.addReviewEntry(
      subSceneId: first.id,
      category: SubSceneReviewCategory.sentenceChinese,
      reviewer: '作者',
      content: '逐句检查这一段。',
    );
    expect(store.subScenes.single.title, '第一场');
    expect(store.reviewsFor(first.id).single.reviewer, '作者');

    workspace.createProject();
    expect(store.subScenes, isEmpty);
    expect(store.reviewsFor(first.id), isEmpty);

    workspace.selectProject(original.id);
    expect(store.subScenes.single.title, '第一场');
    expect(store.reviewsFor(first.id).single.content, '逐句检查这一段。');
  });

  test('SQLite sub-scenes and separate reviewer records persist', () async {
    final directory = await Directory.systemTemp.createTemp('sub_scene_');
    addTearDown(() => directory.delete(recursive: true));
    final dbPath = '${directory.path}/authoring.db';
    final storage = SqliteSubSceneStorage(dbPath: dbPath);
    final store = SubSceneStore(
      storage: storage,
      fallbackProjectId: sceneScopeId,
    );
    addTearDown(store.dispose);

    final firstStart = text.indexOf('第一场');
    final firstEnd = text.indexOf('\n');
    final secondStart = text.indexOf('第二场');
    final first = await store.addSubScene(
      title: ' 第一场 ',
      documentText: text,
      startOffset: firstStart,
      endOffset: firstEnd,
    );
    final second = await store.addSubScene(
      title: '第二场',
      documentText: text,
      startOffset: secondStart,
      endOffset: text.length,
    );
    expect(first.title, '第一场');
    expect(first.anchor.quotedText, text.substring(firstStart, firstEnd));
    expect(store.subScenes.map((item) => item.title), ['第一场', '第二场']);

    final authorEntry = await store.addReviewEntry(
      subSceneId: first.id,
      category: SubSceneReviewCategory.sentenceChinese,
      reviewer: '作者',
      content: '逐句检查中文搭配。',
    );
    final modelEntry = await store.addReviewEntry(
      subSceneId: first.id,
      category: SubSceneReviewCategory.modelOpinion,
      reviewer: '模型甲',
      content: '认为第一句可以更短。',
    );
    final otherModelEntry = await store.addReviewEntry(
      subSceneId: second.id,
      category: SubSceneReviewCategory.modelOpinion,
      reviewer: '模型乙',
      content: '建议补足挂灯的动作顺序。',
    );
    expect(store.reviewsFor(first.id).map((entry) => entry.reviewer), [
      '作者',
      '模型甲',
    ]);
    expect(
      SubSceneReviewEntry.fromJson(authorEntry.toJson()).toJson(),
      authorEntry.toJson(),
    );
    expect(ChapterSubScene.fromJson(first.toJson()).toJson(), first.toJson());

    final renamed = await store.updateSubSceneTitle(
      id: first.id,
      title: '第一场 传消息',
    );
    expect(renamed.title, '第一场 传消息');
    final editedReview = await store.updateReviewEntry(
      id: modelEntry.id,
      category: SubSceneReviewCategory.action,
      reviewer: '模型甲',
      content: '动作衔接可以更明确。',
    );
    expect(editedReview.category, SubSceneReviewCategory.action);

    final reopened = SubSceneStore(
      storage: SqliteSubSceneStorage(dbPath: dbPath),
      fallbackProjectId: sceneScopeId,
    );
    addTearDown(reopened.dispose);
    expect(reopened.subScenes.map((item) => item.title), ['第一场 传消息', '第二场']);
    expect(reopened.reviewsFor(first.id).map((entry) => entry.toJson()), [
      authorEntry.toJson(),
      editedReview.toJson(),
    ]);
    expect(reopened.reviewsFor(second.id).single.id, otherModelEntry.id);

    reopened.relocateForText('序幕。\n$text');
    final moved = reopened.subScenes.firstWhere((item) => item.id == first.id);
    expect(moved.start, firstStart + '序幕。\n'.length);
    expect(moved.end, firstEnd + '序幕。\n'.length);
    expect(moved.anchor.matchState, AnchorMatchState.reanchored);

    await reopened.removeSubScene(first.id);
    expect(reopened.subScenes.single.id, second.id);
    expect(reopened.reviewsFor(first.id), isEmpty);
    final afterDelete = SubSceneStore(
      storage: SqliteSubSceneStorage(dbPath: dbPath),
      fallbackProjectId: sceneScopeId,
    );
    addTearDown(afterDelete.dispose);
    expect(afterDelete.subScenes.single.id, second.id);
    expect(afterDelete.reviewsFor(first.id), isEmpty);
    expect(afterDelete.reviewsFor(second.id).single.id, otherModelEntry.id);
  });

  test(
    'sub-scene inputs are validated and project cleanup is scoped',
    () async {
      final directory = await Directory.systemTemp.createTemp('sub_scene_');
      addTearDown(() => directory.delete(recursive: true));
      final storage = SqliteSubSceneStorage(
        dbPath: '${directory.path}/authoring.db',
      );
      final store = SubSceneStore(
        storage: storage,
        fallbackProjectId: sceneScopeId,
      );
      addTearDown(store.dispose);

      await expectLater(
        store.addSubScene(
          title: '   ',
          documentText: text,
          startOffset: 0,
          endOffset: 5,
        ),
        throwsArgumentError,
      );
      await expectLater(
        store.addSubScene(
          title: '空场',
          documentText: text,
          startOffset: 2,
          endOffset: 2,
        ),
        throwsArgumentError,
      );
      final first = await store.addSubScene(
        title: '第一场',
        documentText: text,
        startOffset: 0,
        endOffset: 5,
      );
      await expectLater(
        store.addReviewEntry(
          subSceneId: first.id,
          category: SubSceneReviewCategory.dialogue,
          reviewer: '  ',
          content: '内容',
        ),
        throwsArgumentError,
      );

      final otherProject = SubSceneStore(
        storage: storage,
        fallbackProjectId: 'book10::scene',
      );
      addTearDown(otherProject.dispose);
      await otherProject.addSubScene(
        title: '另一作品的场',
        documentText: text,
        startOffset: 0,
        endOffset: 5,
      );

      storage.clearProject('book');
      expect(storage.loadSubScenes(sceneScopeId), isEmpty);
      expect(storage.loadReviews(sceneScopeId), isEmpty);
      expect(storage.loadSubScenes('book10::scene'), hasLength(1));
    },
  );
}

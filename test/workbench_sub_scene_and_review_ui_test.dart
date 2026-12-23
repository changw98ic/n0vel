import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/events/app_event_bus.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/desktop_theme.dart';
import 'package:novel_writer/features/workbench/data/quick_mark_storage.dart';
import 'package:novel_writer/features/workbench/data/quick_mark_store.dart';
import 'package:novel_writer/features/workbench/data/sub_scene_storage.dart';
import 'package:novel_writer/features/workbench/data/sub_scene_storage_io.dart';
import 'package:novel_writer/features/workbench/data/sub_scene_store.dart';
import 'package:novel_writer/features/workbench/domain/chapter_sub_scene_models.dart';
import 'package:novel_writer/features/workbench/domain/local_fast_proofreader.dart';
import 'package:novel_writer/features/workbench/domain/quick_mark_models.dart';
import 'package:novel_writer/features/workbench/domain/review_anchor.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_revision_studio_drawer.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_shell_page.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_sub_scene_drawer.dart';

import 'test_support/test_registry.dart';

Widget _host(Widget child) => MaterialApp(
  theme: AppTheme.light(),
  home: Scaffold(body: Center(child: child)),
);

void _useTallTestView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets(
    'revision drawer filters local categories, converts and dismisses findings',
    (tester) async {
      _useTallTestView(tester);
      const annotationText = '第一段。\n第二段。\n第三段。';
      final annotation = QuickMarkAnnotation(
        id: 'annotation-1',
        sceneScopeId: 'book::scene',
        category: QuickMarkCategory.custom,
        note: '检查三段',
        status: QuickMarkStatus.open,
        anchor: ReviewAnchor.fromSelection(
          id: 'annotation-1',
          sceneScopeId: 'book::scene',
          documentText: annotationText,
          startOffset: 0,
          endOffset: annotationText.length,
        ),
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      final report = const LocalFastProofreader().check(
        sceneScopeId: 'book::scene',
        documentText: '他自已走了。\n\n大约十点左右到了。',
        categories: {
          LocalProofreadCategory.typo,
          LocalProofreadCategory.collocation,
        },
      );
      final typoFinding = report.findings.singleWhere(
        (finding) => finding.category == LocalProofreadCategory.typo,
      );
      final collocationFinding = report.findings.singleWhere(
        (finding) => finding.category == LocalProofreadCategory.collocation,
      );
      var selected = {
        LocalProofreadCategory.typo,
        LocalProofreadCategory.collocation,
      };
      final dismissed = <String>{};
      LocalProofreadFinding? converted;

      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 1400,
            child: StatefulBuilder(
              builder: (context, setState) => WorkbenchRevisionStudioDrawer(
                annotations: [annotation],
                selectedAnnotationIds: const {},
                localReport: report,
                qualityReport: null,
                comparison: null,
                canGenerateAi: false,
                isGeneratingAi: false,
                onSelectionChanged: (_) {},
                onBatchRevise: (_) {},
                onJumpToAnchor: (_) {},
                onRepairAnchor: (_) {},
                onEditNote: (_) {},
                onToggleResolved: (_) {},
                onDelete: (_) {},
                onRunLocalCheck: () {},
                onTriggerQualityRating: () {},
                onJumpToEvidence: (_) {},
                onClose: () {},
                selectedLocalCategories: selected,
                onLocalCategoriesChanged: (next) =>
                    setState(() => selected = next),
                dismissedLocalFindingIds: dismissed,
                onDismissLocalFinding: (finding) =>
                    setState(() => dismissed.add(finding.id)),
                onCreateQuickMarkFromFinding: (finding) => converted = finding,
              ),
            ),
          ),
        ),
      );

      expect(find.text('覆盖 3 段 · 12 字'), findsOneWidget);
      expect(find.text('错别字（1）'), findsOneWidget);
      expect(find.text('中文搭配（1）'), findsOneWidget);
      expect(find.text('疑似错别字'), findsOneWidget);
      expect(find.text('约数重复'), findsOneWidget);
      expect(find.textContaining('问题数 2'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('local-check-category-typo')));
      await tester.pumpAndSettle();
      expect(selected, {LocalProofreadCategory.collocation});
      expect(find.text('疑似错别字'), findsNothing);
      expect(find.text('约数重复'), findsOneWidget);
      expect(find.text('中文搭配（1）'), findsOneWidget);
      expect(find.textContaining('问题数 1'), findsOneWidget);

      await tester.tap(find.byTooltip('快速检查结果操作'));
      await tester.pumpAndSettle();
      expect(find.text('转为标注'), findsOneWidget);
      await tester.tap(find.text('转为标注'));
      await tester.pumpAndSettle();
      expect(converted?.id, collocationFinding.id);

      await tester.tap(find.byTooltip('快速检查结果操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('忽略此提示'));
      await tester.pumpAndSettle();
      expect(dismissed, {collocationFinding.id});
      expect(find.text('约数重复'), findsNothing);
      expect(find.text('所选类别问题均已忽略。'), findsOneWidget);
      expect(find.text('所选类别未发现问题。'), findsNothing);
      expect(find.textContaining('问题数 0'), findsOneWidget);
      expect(
        report.findings.map((finding) => finding.id),
        contains(typoFinding.id),
      );
    },
  );

  testWidgets(
    'sub-scene drawer shows coverage, separate reviewers and saves a new review',
    (tester) async {
      _useTallTestView(tester);
      const text = '第一场：铁网两边传消息。\n\n第二场：街坊试着挂顶灯。';
      final firstEnd = text.indexOf('\n');
      final scene = ChapterSubScene(
        id: 'scene-1',
        sceneScopeId: 'book::scene',
        title: '第一场 铁网传消息',
        anchor: ReviewAnchor.fromSelection(
          id: 'scene-1',
          sceneScopeId: 'book::scene',
          documentText: text,
          startOffset: 0,
          endOffset: firstEnd,
        ),
        createdAtMs: 1000,
        updatedAtMs: 1000,
      );
      final authorEntry = SubSceneReviewEntry(
        id: 'entry-1',
        subSceneId: scene.id,
        sceneScopeId: scene.sceneScopeId,
        category: SubSceneReviewCategory.sentenceChinese,
        reviewer: '作者',
        content: '逐句检查这一段。',
        createdAtMs: 1000,
        updatedAtMs: 1000,
      );
      final modelEntry = SubSceneReviewEntry(
        id: 'entry-2',
        subSceneId: scene.id,
        sceneScopeId: scene.sceneScopeId,
        category: SubSceneReviewCategory.modelOpinion,
        reviewer: '模型甲',
        content: '认为消息来源需要补足。',
        createdAtMs: 2000,
        updatedAtMs: 2000,
      );
      var selectedScene = false;
      var askedAi = false;
      var deletedScene = false;
      SubSceneReviewEntry? deletedReview;
      final added =
          <
            ({SubSceneReviewCategory category, String reviewer, String content})
          >[];

      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 1400,
            child: WorkbenchSubSceneDrawer(
              subScenes: [scene],
              reviewsBySubSceneId: {
                scene.id: [authorEntry, modelEntry],
              },
              activeSubSceneId: scene.id,
              onSelectSubScene: (_) => selectedScene = true,
              onAskAiAboutSubScene: (_) => askedAi = true,
              onRenameSubScene: (_, _) async {},
              onDeleteSubScene: (_) async => deletedScene = true,
              onRepairSubScene: (_) async {},
              onAddReview:
                  ({
                    required subScene,
                    required category,
                    required reviewer,
                    required content,
                  }) async {
                    added.add((
                      category: category,
                      reviewer: reviewer,
                      content: content,
                    ));
                  },
              onUpdateReview:
                  ({
                    required subScene,
                    required entry,
                    required category,
                    required reviewer,
                    required content,
                  }) async {},
              onDeleteReview: (entry) => deletedReview = entry,
              onClose: () {},
            ),
          ),
        ),
      );

      expect(find.text('分场审阅（1）'), findsOneWidget);
      expect(find.text('第一场 铁网传消息'), findsOneWidget);
      expect(find.text('覆盖 1 段 · $firstEnd 字'), findsOneWidget);
      expect(find.text('当前审阅分场 · 2 条记录'), findsOneWidget);
      expect(find.text('作者'), findsOneWidget);
      expect(find.text('模型甲'), findsOneWidget);
      expect(find.text('逐句检查这一段。'), findsOneWidget);
      expect(find.text('认为消息来源需要补足。'), findsOneWidget);

      await tester.tap(find.text('第一场 铁网传消息'));
      await tester.pumpAndSettle();
      expect(selectedScene, isTrue);

      await tester.tap(find.text('带入 AI 对话'));
      await tester.pumpAndSettle();
      expect(askedAi, isTrue);

      await tester.tap(find.text('添加审阅记录'));
      await tester.pumpAndSettle();
      expect(find.text('审阅类别'), findsOneWidget);
      expect(find.text('不同模型请分别填写名称，便于以后比较。'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), '模型乙');
      await tester.enterText(find.byType(TextField).at(1), '逐句检查意见。');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(added, [
        (
          category: SubSceneReviewCategory.sentenceChinese,
          reviewer: '模型乙',
          content: '逐句检查意见。',
        ),
      ]);

      await tester.tap(find.byTooltip('审阅记录操作').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除记录'));
      await tester.pumpAndSettle();
      expect(deletedReview?.id, authorEntry.id);

      await tester.tap(find.byTooltip('分场操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除分场'));
      await tester.pumpAndSettle();
      expect(find.textContaining('及其 2 条审阅记录'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await tester.pumpAndSettle();
      expect(deletedScene, isTrue);
    },
  );

  testWidgets('sub-scene drawer shows the empty state and tool window width', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        SizedBox(
          height: 300,
          child: WorkbenchSubSceneDrawer(
            subScenes: const [],
            reviewsBySubSceneId: const {},
            activeSubSceneId: null,
            onSelectSubScene: (_) {},
            onAskAiAboutSubScene: (_) {},
            onRenameSubScene: (_, _) async {},
            onDeleteSubScene: (_) async {},
            onRepairSubScene: (_) async {},
            onAddReview:
                ({
                  required subScene,
                  required category,
                  required reviewer,
                  required content,
                }) async {},
            onUpdateReview:
                ({
                  required subScene,
                  required entry,
                  required category,
                  required reviewer,
                  required content,
                }) async {},
            onDeleteReview: (_) {},
            onClose: () {},
          ),
        ),
      ),
    );
    expect(find.text('本场还没有分场。\n在正文中选中一段内容，右键选择“保存为分场”。'), findsOneWidget);
    final box = tester.getSize(find.byType(WorkbenchSubSceneDrawer));
    expect(box.width, DesktopLayoutTokens.workbenchToolWindowWidth);
  });

  testWidgets('WorkbenchSubSceneDrawer renders with empty reviews map', (
    tester,
  ) async {
    _useTallTestView(tester);
    const text = '第一场：铁网两边传消息。';
    final scene = ChapterSubScene(
      id: 'scene-1',
      sceneScopeId: 'book::scene',
      title: '第一场 铁网传消息',
      anchor: ReviewAnchor.fromSelection(
        id: 'scene-1',
        sceneScopeId: 'book::scene',
        documentText: text,
        startOffset: 0,
        endOffset: text.length,
      ),
      createdAtMs: 1000,
      updatedAtMs: 1000,
    );
    await tester.pumpWidget(
      _host(
        WorkbenchSubSceneDrawer(
          subScenes: [scene],
          reviewsBySubSceneId: const {},
          activeSubSceneId: scene.id,
          onSelectSubScene: (_) {},
          onAskAiAboutSubScene: (_) {},
          onRenameSubScene: (_, _) async {},
          onDeleteSubScene: (_) async {},
          onRepairSubScene: (_) async {},
          onAddReview:
              ({
                required subScene,
                required category,
                required reviewer,
                required content,
              }) async {},
          onUpdateReview:
              ({
                required subScene,
                required entry,
                required category,
                required reviewer,
                required content,
              }) async {},
          onDeleteReview: (_) {},
          onClose: () {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('当前审阅分场 · 0 条记录'), findsOneWidget);
    expect(find.text('这个分场还没有审阅记录。'), findsOneWidget);
  });

  testWidgets(
    'local proofread shows all-dismissed message when findings are dismissed',
    (tester) async {
      _useTallTestView(tester);
      const text = '他自已走了。';
      final report = const LocalFastProofreader().check(
        sceneScopeId: 'book::scene',
        documentText: text,
        categories: {LocalProofreadCategory.typo},
      );
      expect(report.findings, hasLength(1));
      final dismissed = <String>{};
      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 1400,
            child: StatefulBuilder(
              builder: (context, setState) {
                return WorkbenchRevisionStudioDrawer(
                  annotations: const [],
                  selectedAnnotationIds: const {},
                  localReport: report,
                  qualityReport: null,
                  comparison: null,
                  canGenerateAi: false,
                  isGeneratingAi: false,
                  onSelectionChanged: (_) {},
                  onBatchRevise: (_) {},
                  onJumpToAnchor: (_) {},
                  onRepairAnchor: (_) {},
                  onEditNote: (_) {},
                  onToggleResolved: (_) {},
                  onDelete: (_) {},
                  onRunLocalCheck: () {},
                  onTriggerQualityRating: () {},
                  onJumpToEvidence: (_) {},
                  onClose: () {},
                  selectedLocalCategories: {LocalProofreadCategory.typo},
                  onLocalCategoriesChanged: (_) {},
                  dismissedLocalFindingIds: dismissed,
                  onDismissLocalFinding: (finding) =>
                      setState(() => dismissed.add(finding.id)),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('快速检查结果操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('忽略此提示'));
      await tester.pumpAndSettle();
      expect(find.text('所选类别问题均已忽略。'), findsOneWidget);
      expect(find.text('所选类别未发现问题。'), findsNothing);
    },
  );

  testWidgets(
    'resolved sub-scene offers repair menu and shows resolved excerpt after relocation',
    (tester) async {
      _useTallTestView(tester);
      final base = ReviewAnchor.fromSelection(
        id: 'scene-1',
        sceneScopeId: 'book::scene',
        documentText: '旧内容',
        startOffset: 0,
        endOffset: 3,
      );
      final scene = ChapterSubScene(
        id: 'scene-1',
        sceneScopeId: 'book::scene',
        title: '第一场 雾港',
        anchor: base.copyWith(
          matchState: AnchorMatchState.reanchored,
          lastResolvedStart: 3,
          lastResolvedEnd: 6,
          resolvedQuotedText: '新句子',
        ),
        createdAtMs: 1000,
        updatedAtMs: 1000,
      );
      var repaired = false;
      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 1400,
            child: WorkbenchSubSceneDrawer(
              subScenes: [scene],
              reviewsBySubSceneId: const {},
              activeSubSceneId: scene.id,
              onSelectSubScene: (_) {},
              onAskAiAboutSubScene: (_) {},
              onRenameSubScene: (_, _) async {},
              onDeleteSubScene: (_) async {},
              onRepairSubScene: (subScene) async {
                repaired = subScene.id == scene.id;
              },
              onAddReview:
                  ({
                    required subScene,
                    required category,
                    required reviewer,
                    required content,
                  }) async {},
              onUpdateReview:
                  ({
                    required subScene,
                    required entry,
                    required category,
                    required reviewer,
                    required content,
                  }) async {},
              onDeleteReview: (_) {},
              onClose: () {},
            ),
          ),
        ),
      );
      expect(find.text('新句子'), findsOneWidget);
      expect(find.text('旧内容'), findsNothing);
      expect(find.text('覆盖 1 段 · 3 字'), findsOneWidget);

      await tester.tap(find.byTooltip('分场操作'));
      await tester.pumpAndSettle();
      expect(find.text('用当前选区重新定位'), findsOneWidget);
      await tester.tap(find.text('用当前选区重新定位'));
      await tester.pumpAndSettle();
      expect(repaired, isTrue);
    },
  );

  test(
    'SubSceneStore keeps in-memory sub-scenes and reviews when storage delete throws',
    () async {
      const scopeId = 'book::scene';
      final storage = _ControlledSubSceneStorage();
      final store = SubSceneStore(storage: storage, fallbackProjectId: scopeId);
      addTearDown(store.dispose);
      const text = '第一场正文。';
      final subScene = await store.addSubScene(
        title: '第一场',
        documentText: text,
        startOffset: 0,
        endOffset: text.length,
      );
      final review = await store.addReviewEntry(
        subSceneId: subScene.id,
        category: SubSceneReviewCategory.sentenceChinese,
        reviewer: '作者',
        content: '检查这句。',
      );

      storage.failRemoveSubScene = true;
      await expectLater(
        store.removeSubScene(subScene.id),
        throwsA(isA<StateError>()),
      );
      expect(store.subScenes.map((item) => item.id), [subScene.id]);
      expect(store.reviewsFor(subScene.id).map((item) => item.id), [review.id]);

      storage.failRemoveReview = true;
      await expectLater(
        store.removeReviewEntry(review.id),
        throwsA(isA<StateError>()),
      );
      expect(store.reviewsFor(subScene.id).map((item) => item.id), [review.id]);
    },
  );

  test('sub-scene storage reports cross-scene conflicts distinctly', () async {
    final directory = await Directory.systemTemp.createTemp(
      'sub_scene_conflict_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final storage = SqliteSubSceneStorage(
      dbPath: '${directory.path}/authoring.db',
    );
    const text = '第一场正文。';
    final anchorA = ReviewAnchor.fromSelection(
      id: 'duplicate-id',
      sceneScopeId: 'book::scene-a',
      documentText: text,
      startOffset: 0,
      endOffset: text.length,
    );
    final first = ChapterSubScene(
      id: 'duplicate-id',
      sceneScopeId: 'book::scene-a',
      title: '第一场',
      anchor: anchorA,
      createdAtMs: 1,
      updatedAtMs: 1,
    );
    storage.upsertSubScene(first);
    final conflictScene = ChapterSubScene(
      id: 'duplicate-id',
      sceneScopeId: 'book::scene-b',
      title: '第二场',
      anchor: anchorA.copyWith(sceneScopeId: 'book::scene-b'),
      createdAtMs: 2,
      updatedAtMs: 2,
    );
    expect(
      () => storage.upsertSubScene(conflictScene),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('Sub-scene belongs to another scene'),
        ),
      ),
    );

    final review = SubSceneReviewEntry(
      id: 'duplicate-review',
      subSceneId: first.id,
      sceneScopeId: first.sceneScopeId,
      category: SubSceneReviewCategory.modelOpinion,
      reviewer: '模型',
      content: '意见。',
      createdAtMs: 1,
      updatedAtMs: 1,
    );
    storage.upsertReview(review);
    final conflictReview = SubSceneReviewEntry(
      id: review.id,
      subSceneId: first.id,
      sceneScopeId: 'book::scene-b',
      category: review.category,
      reviewer: review.reviewer,
      content: review.content,
      createdAtMs: 2,
      updatedAtMs: 2,
    );
    expect(
      () => storage.upsertReview(conflictReview),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('Review entry belongs to another scene'),
        ),
      ),
    );
  });

  testWidgets(
    'converting local proofread finding to quick mark does not show success toast on storage failure',
    (tester) async {
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      registry.registerFactory<QuickMarkStore>(
        (r) => QuickMarkStore(
          storage: _ControlledQuickMarkStorage(),
          workspaceStore: r.resolve<AppWorkspaceStore>(),
          eventBus: r.resolve<AppEventBus>(),
        ),
      );
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '快速检查失败测试');
      workspace.createScene('测试场景');
      await registry.resolve<AppDraftStore>().updateTextAndPersist('他自已走了。');

      await _pumpWorkbenchShell(tester, registry);
      await _openRailMoreTool(tester, '快速检查');
      expect(find.text('疑似错别字'), findsOneWidget);

      await tester.tap(find.byTooltip('快速检查结果操作').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('转为标注'));
      await tester.pumpAndSettle();

      expect(find.textContaining('转为标注失败：'), findsOneWidget);
      expect(find.text('已转为标注'), findsNothing);
      expect(registry.resolve<QuickMarkStore>().openAnnotations, isEmpty);
    },
  );

  testWidgets(
    'switching local check categories recomputes canon conflicts after editing the draft',
    (tester) async {
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '快速检查设定冲突测试');
      workspace.createScene('测试场景');
      workspace.createCharacter(name: '林舟', summary: '林舟17岁。');
      await registry.resolve<AppDraftStore>().updateTextAndPersist('港口飘起了细雨。');

      await _pumpWorkbenchShell(tester, registry);
      await _openRailMoreTool(tester, '快速检查');
      expect(find.text('设定冲突'), findsOneWidget);
      expect(find.text('设定冲突 1'), findsNothing);

      await tester.enterText(
        find.byKey(WorkbenchShellPage.editorTextFieldKey),
        '林舟18岁。',
      );
      await tester.pump();
      final continuityChip = find.byKey(
        const ValueKey<String>('local-check-category-continuity'),
      );
      await tester.tap(continuityChip);
      await tester.pumpAndSettle();
      expect(find.text('设定冲突 1'), findsNothing);
      await tester.tap(continuityChip);
      await tester.pumpAndSettle();
      expect(find.text('设定冲突 1'), findsOneWidget);
    },
  );

  testWidgets('deleting sub-scene keeps selection when storage remove fails', (
    tester,
  ) async {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final storage = _ControlledSubSceneStorage();
    registry.registerFactory<SubSceneStore>(
      (r) => SubSceneStore(
        storage: storage,
        workspaceStore: r.resolve<AppWorkspaceStore>(),
        eventBus: r.resolve<AppEventBus>(),
      ),
    );
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '分场删除失败测试');
    workspace.createScene('测试场景');
    const text = '第一场正文。';
    await registry.resolve<AppDraftStore>().updateTextAndPersist(text);
    final subScenes = registry.resolve<SubSceneStore>();
    final subScene = await subScenes.addSubScene(
      title: '第一场',
      documentText: text,
      startOffset: 0,
      endOffset: text.length,
    );
    storage.failRemoveSubScene = true;

    await _pumpWorkbenchShell(tester, registry);
    await _openRailMoreTool(tester, '分场审阅');
    await tester.tap(find.text('第一场'));
    await tester.pumpAndSettle();
    expect(find.text('当前审阅分场 · 0 条记录'), findsOneWidget);

    await tester.tap(find.byTooltip('分场操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除分场'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    expect(find.textContaining('分场删除失败：'), findsOneWidget);
    expect(find.text('当前审阅分场 · 0 条记录'), findsOneWidget);
    expect(subScenes.subScenes.map((item) => item.id), [subScene.id]);
  });
}

Future<void> _openRailMoreTool(WidgetTester tester, String tooltip) async {
  await tester.tap(find.byTooltip('更多工具'));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip(tooltip));
  await tester.pumpAndSettle();
}

Future<void> _pumpWorkbenchShell(
  WidgetTester tester,
  ServiceRegistry registry,
) async {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [serviceRegistryProvider.overrideWithValue(registry)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const WorkbenchShellPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _ControlledSubSceneStorage implements SubSceneStorage {
  final _inner = InMemorySubSceneStorage();
  bool failRemoveSubScene = false;
  bool failRemoveReview = false;

  @override
  List<ChapterSubScene> loadSubScenes(String sceneScopeId) =>
      _inner.loadSubScenes(sceneScopeId);

  @override
  List<SubSceneReviewEntry> loadReviews(String sceneScopeId) =>
      _inner.loadReviews(sceneScopeId);

  @override
  void upsertSubScene(ChapterSubScene subScene) =>
      _inner.upsertSubScene(subScene);

  @override
  void removeSubScene(String sceneScopeId, String id) {
    if (failRemoveSubScene) throw StateError('Sub-scene delete failed');
    _inner.removeSubScene(sceneScopeId, id);
  }

  @override
  void upsertReview(SubSceneReviewEntry entry) => _inner.upsertReview(entry);

  @override
  void removeReview(String sceneScopeId, String id) {
    if (failRemoveReview) throw StateError('Review delete failed');
    _inner.removeReview(sceneScopeId, id);
  }

  @override
  void clearProject(String projectId) => _inner.clearProject(projectId);
}

class _ControlledQuickMarkStorage extends InMemoryQuickMarkStorage {
  @override
  void insert(QuickMarkAnnotation annotation) {
    throw StateError('quick mark storage failed');
  }
}

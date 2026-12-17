import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/desktop_theme.dart';
import 'package:novel_writer/features/workbench/domain/chapter_sub_scene_models.dart';
import 'package:novel_writer/features/workbench/domain/local_fast_proofreader.dart';
import 'package:novel_writer/features/workbench/domain/quick_mark_models.dart';
import 'package:novel_writer/features/workbench/domain/review_anchor.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_revision_studio_drawer.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_sub_scene_drawer.dart';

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
      expect(find.text('所选类别未发现问题。'), findsOneWidget);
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
      expect(
        find.text('位置 0–$firstEnd · 覆盖 1 段 · $firstEnd 字'),
        findsOneWidget,
      );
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
    expect(find.text('本场还没有分场。\n在正文中选中一场戏，右键选择“保存为一场戏”。'), findsOneWidget);
    final box = tester.getSize(find.byType(WorkbenchSubSceneDrawer));
    expect(box.width, DesktopLayoutTokens.workbenchToolWindowWidth);
  });
}

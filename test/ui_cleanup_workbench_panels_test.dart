import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/state/app_version_models.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/desktop_status_modal.dart';
import 'package:novel_writer/domain/workspace_models.dart';
import 'package:novel_writer/features/workbench/data/workbench_ai_controller.dart';
import 'package:novel_writer/features/workbench/domain/chapter_quality_report_models.dart';
import 'package:novel_writer/features/workbench/domain/chapter_sub_scene_models.dart';
import 'package:novel_writer/features/workbench/domain/dialogue_parser.dart';
import 'package:novel_writer/features/workbench/domain/quick_mark_models.dart';
import 'package:novel_writer/features/workbench/domain/review_anchor.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_ai_diff_dialog.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_ai_review_dialog.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_ai_revision_helpers.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_dialogue_panel.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_onboarding_tour.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_quick_mark_menu.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_revision_studio_drawer.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_snapshot_drawer.dart';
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

void _useTestView(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets(
    'onboarding tour shows exactly three concise welcome pages without internal tool names',
    (tester) async {
      _useTestView(tester, const Size(1400, 1000));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showOnboardingCarouselDialog(context),
                  child: const Text('打开引导'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开引导'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('onboarding-carousel-dialog')),
        findsOneWidget,
      );
      expect(find.text('n0vel 使用指南'), findsOneWidget);
      expect(find.text('1. 开书与写作'), findsOneWidget);
      expect(find.text('2. 划词批改'), findsOneWidget);
      expect(find.text('3. 对照、资料与快照'), findsOneWidget);
      expect(find.textContaining('4.'), findsNothing);
      final pageView = tester.widget<PageView>(find.byType(PageView));
      expect(
        (pageView.childrenDelegate as SliverChildBuilderDelegate).childCount,
        3,
      );
      for (final tool in [
        'AGY',
        'WorkBuddy',
        'DeepSeek',
        'Qoder',
        'Codex',
        'Claude Code',
        'OpenCode',
        'Cursor',
      ]) {
        expect(find.textContaining(tool), findsNothing);
      }

      expect(find.text('新建作品'), findsOneWidget);
      expect(find.text('排版与专注'), findsOneWidget);
      expect(find.text('按需连接 AI'), findsOneWidget);
      expect(find.text('下一步'), findsOneWidget);

      await tester.tap(find.text('下一步'));
      await tester.pumpAndSettle();
      expect(find.text('添加标注'), findsOneWidget);
      expect(find.text('AI 批量修订'), findsOneWidget);
      expect(find.text('逐条对比采纳'), findsOneWidget);
      expect(find.text('上一步'), findsOneWidget);

      await tester.tap(find.text('下一步'));
      await tester.pumpAndSettle();
      expect(find.text('分屏对照'), findsOneWidget);
      expect(find.text('上下文、对白与分场'), findsOneWidget);
      expect(find.text('版本快照'), findsOneWidget);
      expect(find.text('开始写作'), findsOneWidget);
    },
  );

  testWidgets(
    'quick mark composer labels the note field and uses 添加标注 action',
    (tester) async {
      ({QuickMarkCategory category, String note})? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await showQuickMarkPickerPopover(
                      context,
                      quotedText: '旧门',
                    );
                  },
                  child: const Text('打开标注'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开标注'));
      await tester.pumpAndSettle();

      final noteField = find.byType(TextField);
      expect(noteField, findsOneWidget);
      expect(tester.widget<TextField>(noteField).decoration?.labelText, '标注意见');
      expect(find.widgetWithText(FilledButton, '添加标注'), findsOneWidget);
      expect(find.text('确认'), findsNothing);

      await tester.enterText(noteField, '改成铁门');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '添加标注'));
      await tester.pumpAndSettle();
      expect(result?.note, '改成铁门');
    },
  );

  testWidgets(
    'sub-scene drawer shows coverage summary without raw offsets and plain relocation state',
    (tester) async {
      _useTallTestView(tester);
      const text = '第一场：铁网两边传消息。\n\n第二场：街坊试着挂顶灯。';
      const unresolvedQuote = '第二场：街坊试着挂顶灯。';
      final firstEnd = text.indexOf('\n');
      final resolved = ChapterSubScene(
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
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      final unresolvedStart = text.indexOf(unresolvedQuote);
      final unresolved = ChapterSubScene(
        id: 'scene-2',
        sceneScopeId: 'book::scene',
        title: '第二场 挂顶灯',
        anchor: ReviewAnchor.fromSelection(
          id: 'scene-2',
          sceneScopeId: 'book::scene',
          documentText: text,
          startOffset: unresolvedStart,
          endOffset: text.length,
        ).copyWith(matchState: AnchorMatchState.needsRelocation),
        createdAtMs: 1,
        updatedAtMs: 1,
      );

      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 1400,
            child: WorkbenchSubSceneDrawer(
              subScenes: [resolved, unresolved],
              reviewsBySubSceneId: const {},
              activeSubSceneId: resolved.id,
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

      expect(find.text('覆盖 1 段 · $firstEnd 字'), findsOneWidget);
      expect(
        find.text(
          '原覆盖 1 段 · ${unresolvedQuote.replaceAll(RegExp(r'\s+'), '').length} 字',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(RegExp(r'位置\s*\d+\s*[–-]\s*\d+')),
        findsNothing,
      );
      expect(find.text('原文已改动，需要重新定位'), findsOneWidget);
      expect(find.text('这个分场还没有审阅记录。'), findsOneWidget);

      await tester.tap(find.text('添加审阅记录'));
      await tester.pumpAndSettle();
      final reviewFields = tester.widgetList<TextField>(find.byType(TextField));
      expect(
        reviewFields.any((field) => field.decoration?.labelText == '审阅内容'),
        isTrue,
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 400,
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
    },
  );

  testWidgets('sub-scene title dialog defaults to 保存为分场 with a labeled field', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showSubSceneTitleDialog(context),
                child: const Text('打开分场'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开分场'));
    await tester.pumpAndSettle();
    expect(find.text('保存为分场'), findsOneWidget);
    expect(find.text('分场标题'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'revision drawer folds model and token metadata and compresses status badges',
    (tester) async {
      _useTallTestView(tester);
      const text = '柳溪推开旧门。';
      final historical = QuickMarkAnnotation(
        id: 'annotation-1',
        sceneScopeId: 'book::scene',
        category: QuickMarkCategory.custom,
        note: '旧句子',
        status: QuickMarkStatus.resolved,
        anchor: ReviewAnchor.fromSelection(
          id: 'annotation-1',
          sceneScopeId: 'book::scene',
          documentText: text,
          startOffset: 0,
          endOffset: 3,
        ).copyWith(matchState: AnchorMatchState.needsRelocation),
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      final resolved = QuickMarkAnnotation(
        id: 'annotation-2',
        sceneScopeId: 'book::scene',
        category: QuickMarkCategory.custom,
        note: '旧门',
        status: QuickMarkStatus.resolved,
        anchor:
            ReviewAnchor.fromSelection(
              id: 'annotation-2',
              sceneScopeId: 'book::scene',
              documentText: text,
              startOffset: 4,
              endOffset: 6,
            ).copyWith(
              matchState: AnchorMatchState.reanchored,
              lastResolvedStart: 4,
              lastResolvedEnd: 6,
              finalQuotedText: '铁门',
            ),
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      const report = ChapterQualityReportRecord(
        id: 'report-1',
        projectId: 'project-1',
        sceneScopeId: 'book::scene',
        chapterKey: 'chapter-1',
        contentHash: 'hash',
        evaluatorVersion: 'qidian:test',
        status: QualityReportStatus.ready,
        tokenUsage: ChapterQualityTokenUsage(
          promptTokens: 124,
          completionTokens: 56,
          totalTokens: 180,
          providerModel: 'gpt-4.1-mini',
        ),
        evaluatedAtMs: 1,
      );

      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 1600,
            child: WorkbenchRevisionStudioDrawer(
              annotations: [historical, resolved],
              selectedAnnotationIds: const {},
              localReport: null,
              qualityReport: report,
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
            ),
          ),
        ),
      );

      expect(find.byTooltip('关闭批改'), findsOneWidget);
      expect(find.byTooltip('关闭审校与评分'), findsNothing);
      expect(find.text('历史记录'), findsOneWidget);
      expect(find.text('已解决'), findsOneWidget);
      expect(find.text('锚点需修复'), findsNothing);
      expect(find.text('当前正文为原句'), findsNothing);
      expect(find.text('已重新定位'), findsNothing);

      await tester.tap(find.text('章节评分'));
      await tester.pumpAndSettle();
      expect(find.text('评分范围：当前场景正文'), findsOneWidget);
      expect(find.text('模型与 Token'), findsOneWidget);
      const metadata = '模型：gpt-4.1-mini · Token：180（输入 124 / 输出 56）';
      expect(find.text(metadata), findsNothing);
      await tester.tap(find.text('模型与 Token'));
      await tester.pumpAndSettle();
      expect(find.text(metadata), findsOneWidget);
    },
  );

  testWidgets('snapshot drawer uses 版本快照 naming and clear restore action', (
    tester,
  ) async {
    _useTallTestView(tester);
    var saved = false;
    VersionEntry? restored;
    await tester.pumpWidget(
      _host(
        SizedBox(
          height: 600,
          child: WorkbenchSnapshotDrawer(
            entries: const [
              VersionEntry(
                label: '手动快照',
                content: '旧正文',
                kind: VersionSnapshotKind.manual,
                createdAtMs: 1000,
              ),
            ],
            currentText: '新正文',
            onSaveSnapshot: () => saved = true,
            onRestoreSnapshot: (entry) => restored = entry,
            onClose: () {},
          ),
        ),
      ),
    );
    expect(find.text('版本快照'), findsOneWidget);
    expect(find.byTooltip('关闭版本快照'), findsOneWidget);
    expect(find.text('保存快照'), findsOneWidget);
    expect(find.text('恢复到此版本'), findsOneWidget);
    expect(find.text('版本恢复点'), findsNothing);
    expect(find.text('立即保存快照'), findsNothing);
    expect(find.text('恢复'), findsNothing);

    await tester.tap(find.text('保存快照'));
    await tester.pump();
    expect(saved, isTrue);
    await tester.tap(find.text('恢复到此版本'));
    await tester.pump();
    expect(restored?.label, '手动快照');

    await tester.pumpWidget(
      _host(
        SizedBox(
          height: 400,
          child: WorkbenchSnapshotDrawer(
            entries: const [],
            currentText: '',
            onSaveSnapshot: () {},
            onRestoreSnapshot: (_) {},
            onClose: () {},
          ),
        ),
      ),
    );
    expect(find.text('暂无版本快照'), findsOneWidget);
  });

  testWidgets(
    'AI review dialog uses a single scroll layer with fixed actions',
    (tester) async {
      _useTestView(tester, const Size(900, 520));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    barrierLabel: '关闭',
                    builder: (_) => WorkbenchAiReviewDialog(
                      reviewTitle: 'AI 批量修订',
                      blocks: const [
                        WorkbenchAiReviewBlock(
                          blockLabel: '第 1 处',
                          previousText: '',
                          originalText: '旧门',
                          nextText: '',
                          authorPrompt: '错别字',
                          suggestionText: '铁门',
                        ),
                      ],
                      metadata: const AiRequestMetadata(
                        providerSummary: '测试服务',
                        endpointLabel: 'test-endpoint',
                        styleSummary: '克制',
                        sceneSummary: '第 1 章',
                        characterSummary: '人物：柳溪',
                        worldSummary: '设定：旧港',
                      ),
                      original: '柳溪推开旧门。',
                      continueMode: false,
                      onAccept: (_, _) async => null,
                      onReject: () {},
                    ),
                  ),
                  child: const Text('打开审校'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开审校'));
      await tester.pumpAndSettle();

      final dialog = find.byType(WorkbenchAiReviewDialog);
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(
          of: dialog,
          matching: find.byType(SingleChildScrollView),
        ),
        findsOneWidget,
      );
      expect(find.text('请求详情'), findsOneWidget);
      expect(find.byType(SemanticDiffView), findsOneWidget);
      expect(find.text('拒绝变更'), findsOneWidget);
      expect(find.text('接受变更'), findsOneWidget);
      expect(
        tester.getBottomRight(find.text('接受变更')).dy,
        lessThanOrEqualTo(520),
      );
    },
  );

  testWidgets(
    'dialogue speaker picker uses the unified modal with labeled search and custom input',
    (tester) async {
      _useTallTestView(tester);
      const pending = DialogueSegment(
        index: 1,
        startOffset: 0,
        endOffset: 6,
        quoteText: '「我们走吧」',
        innerText: '我们走吧',
        paragraphIndex: 1,
      );
      final assignments = <(DialogueSegment, String)>[];
      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 600,
            child: WorkbenchDialoguePanel(
              segments: const [pending],
              diagnostics: const [],
              knownCharacterNames: const ['林舟（阿舟）', '周十'],
              characters: const [
                CharacterRecord(
                  id: 'lin',
                  name: '林舟（阿舟）',
                  role: '渡船船工',
                  summary: '熟悉暗礁和潮汐。',
                ),
                CharacterRecord(id: 'zhou', name: '周十', role: '码头账房'),
              ],
              activeSegmentIndex: pending.index,
              onSelectSegment: (_) {},
              onAssignSpeaker: (segment, name) async =>
                  assignments.add((segment, name)),
              onClearManualSpeaker: (_) async {},
              onSelectDiagnostic: (_) {},
              onClose: () {},
            ),
          ),
        ),
      );

      await tester.tap(find.byTooltip('指定第 1 条对白的说话人'));
      await tester.pumpAndSettle();
      expect(find.byType(DesktopModalDialog), findsOneWidget);
      expect(find.text('指定第 1 条对白的说话人'), findsOneWidget);
      final searchField = find.byKey(
        WorkbenchDialoguePanel.speakerSearchFieldKey,
      );
      expect(
        tester.widget<TextField>(searchField).decoration?.labelText,
        '搜索人物',
      );
      expect(find.text('渡船船工'), findsOneWidget);
      expect(find.text('码头账房'), findsOneWidget);

      await tester.enterText(searchField, '阿舟');
      await tester.pumpAndSettle();
      expect(find.text('林舟（阿舟）'), findsOneWidget);
      expect(find.text('周十'), findsNothing);

      await tester.tap(find.text('自定义说话人…'));
      await tester.pumpAndSettle();
      expect(find.text('说话人名称'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '码头守夜人');
      await tester.pump();
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(assignments, [(pending, '码头守夜人')]);

      await tester.tap(find.byTooltip('指定第 1 条对白的说话人'));
      await tester.pumpAndSettle();
      expect(find.byType(DesktopModalDialog), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(DesktopModalDialog), findsNothing);
    },
  );
}

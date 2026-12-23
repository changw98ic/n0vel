import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/events/app_event_bus.dart';
import 'package:novel_writer/app/llm/app_llm_client.dart';
import 'package:novel_writer/app/logging/app_event_log.dart';
import 'package:novel_writer/app/logging/app_event_log_storage.dart';
import 'package:novel_writer/app/navigation/app_navigator.dart';
import 'package:novel_writer/app/navigation/route_registration.dart';
import 'package:novel_writer/app/state/app_ai_history_storage.dart';
import 'package:novel_writer/app/state/app_ai_history_store.dart';
import 'package:novel_writer/app/state/app_draft_storage.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_scene_context_storage.dart';
import 'package:novel_writer/app/state/app_scene_context_store.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_version_storage.dart';
import 'package:novel_writer/app/state/app_version_store.dart';
import 'package:novel_writer/app/state/app_workspace_storage.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/fulltext_search_service.dart';
import 'package:novel_writer/app/state/project_storage.dart';
import 'package:novel_writer/app/state/story_generation_run_storage.dart';
import 'package:novel_writer/app/state/story_generation_run_store.dart';
import 'package:novel_writer/app/state/story_generation_storage.dart';
import 'package:novel_writer/app/state/story_generation_store.dart';
import 'package:novel_writer/app/state/story_outline_storage.dart';
import 'package:novel_writer/app/state/story_outline_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/author_feedback/data/author_feedback_storage.dart';
import 'package:novel_writer/features/author_feedback/data/author_feedback_store.dart';
import 'package:novel_writer/features/import_export/presentation/project_import_export_page.dart';
import 'package:novel_writer/features/review_tasks/data/review_task_storage.dart';
import 'package:novel_writer/features/review_tasks/data/review_task_store.dart';
import 'package:novel_writer/features/scenes/presentation/scene_management_page.dart';
import 'package:novel_writer/features/search/presentation/fulltext_search_page.dart';
import 'package:novel_writer/features/story_generation/plugin/multi_agent_story_studio_plugin.dart';
import 'package:novel_writer/features/workbench/editor/workbench_editor_controller.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_command_palette.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_find_replace_bar.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_shell_page.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_text_helpers.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_snapshot_drawer.dart';
import 'test_support/authoring_search_fixture.dart';

void main() {
  for (final fromOutline in [false, true]) {
    testWidgets(
      'opens the batch selector from ${fromOutline ? 'outline' : 'workbench'}',
      (tester) async {
        final registry = ServiceRegistry();
        addTearDown(registry.disposeAll);
        _registerWorkbenchStores(registry);
        final workspace = registry.resolve<AppWorkspaceStore>();
        workspace.createProject(projectName: '批量入口测试');
        workspace.createScene('归航', chapterLabel: '第 1 章 / 场景 01');
        final first = workspace.currentScene;
        workspace.updateSceneWritingStatus(
          sceneId: first.id,
          status: SceneWritingStatus.completed,
        );
        workspace.createScene('去信', chapterLabel: '第 2 章 / 场景 01');
        final second = workspace.currentScene;
        workspace.createScene('前路', chapterLabel: '第 3 章 / 场景 01');
        final third = workspace.currentScene;
        final storage = InMemoryStoryGenerationRunStorage();
        final projectId = workspace.currentProjectId;
        await storage.save(
          ChapterBatchGenerationJob(
            projectId: projectId,
            createdAtMs: 1,
            items: [
              ChapterBatchItemState(
                chapterLabel: first.chapterOnlyLabel,
                sceneIds: [first.id],
                status: ChapterBatchItemStatus.completed,
              ),
              ChapterBatchItemState(
                chapterLabel: second.chapterOnlyLabel,
                sceneIds: [second.id],
                status: ChapterBatchItemStatus.failed,
                error: '模型连接中断',
              ),
              ChapterBatchItemState(
                chapterLabel: third.chapterOnlyLabel,
                sceneIds: [third.id],
              ),
            ],
          ).toJson(),
          sceneScopeId: '$projectId::',
        );
        _registerStoryRunStore(registry, runStorage: storage);
        await _pumpWorkbench(
          tester,
          registry,
          home: fromOutline
              ? const SceneManagementPage()
              : const WorkbenchShellPage(),
        );
        if (!fromOutline) {
          await tester.tap(find.byKey(WorkbenchShellPage.chapterListToggleKey));
          await tester.pumpAndSettle();
          expect(find.widgetWithText(Chip, '已完成'), findsOneWidget);
          expect(find.widgetWithText(Chip, '失败'), findsOneWidget);
        }
        await tester.tap(find.widgetWithText(OutlinedButton, '多章批量生成'));
        await tester.pumpAndSettle();

        final finished = tester.widget<CheckboxListTile>(
          find.widgetWithText(CheckboxListTile, '第 1 章'),
        );
        expect(finished.onChanged, isNull);
        expect(find.text('已完成 · 不可重复提交'), findsOneWidget);
        expect(find.text('失败 · 模型连接中断'), findsOneWidget);
        expect(
          tester
              .widget<OutlinedButton>(
                find.widgetWithText(OutlinedButton, '续跑失败章节'),
              )
              .onPressed,
          isNotNull,
        );
        for (final title in ['第 2 章', '第 3 章']) {
          final tile = find.widgetWithText(CheckboxListTile, title);
          await tester.tap(tile);
          await tester.pumpAndSettle();
          expect(tester.widget<CheckboxListTile>(tile).value, isTrue);
        }
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, '开始批量生成'))
              .onPressed,
          isNotNull,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('opens project-wide search from the writing menu', (
    tester,
  ) async {
    registerAppRoutes();
    final db = openSearchFixtureDatabase();
    addTearDown(db.dispose);
    final registry = ServiceRegistry();
    addTearDown(registry.disposeAll);
    _registerWorkbenchStores(registry);
    final workspace = registry.resolve<AppWorkspaceStore>();
    final project = workspace.createProject(projectName: '搜索测试');
    final character = workspace.createCharacter();
    workspace.updateCharacter(characterId: character.id, name: '林岚');
    registry.registerSingleton(FulltextSearchService.authoring(db: db));
    seedSearchScene(
      db,
      project.id,
      1,
      'The lighthouse stood on the shore.',
      sceneId: project.sceneId,
      sceneTitle: '旧港',
      characterNames: ['林岚'],
    );

    await _pumpWorkbench(tester, registry);
    await _openWritingMenu(tester);
    await tester.tap(find.text('全文搜索'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('林岚').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(FulltextSearchPage.searchFieldKey),
      'lighthouse',
    );
    await tester.tap(find.byKey(FulltextSearchPage.searchButtonKey));
    await tester.pumpAndSettle();

    expect(find.text('旧港'), findsOneWidget);
    expect(find.text('共 1 条结果，第 1/1 页'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('WorkbenchShellPage restored story runs', () {
    late ServiceRegistry registry;
    late AppWorkspaceStore workspaceStore;
    late StoryGenerationRunStore runStore;

    tearDown(() {
      registry.disposeAll();
    });

    for (final enabled in [true, false]) {
      testWidgets('restored unfinished run with plugin enabled=$enabled', (
        tester,
      ) async {
        registry = ServiceRegistry();
        final runStorage = InMemoryStoryGenerationRunStorage();
        _registerWorkbenchStores(registry);
        if (enabled) {
          await registry.resolve<AppSettingsStore>().setPluginEnabled(
            MultiAgentStoryStudioPlugin.pluginId,
            true,
          );
        }
        workspaceStore = registry.resolve<AppWorkspaceStore>();
        workspaceStore.createProject(projectName: '恢复测试');
        await runStorage.save(
          const StoryGenerationRunSnapshot(
            status: StoryGenerationRunStatus.running,
            sceneId: 'restored-scene',
            sceneLabel: '第 1 章 / 场景 01',
            headline: 'AI 正在写作',
            summary: '应用关闭前仍有一轮生成未完成。',
            stageSummary: '正在准备候选稿',
          ).toJson(),
          sceneScopeId: workspaceStore.currentSceneScopeId,
        );
        runStore = _registerStoryRunStore(registry, runStorage: runStorage);
        await runStore.ready;

        await _pumpWorkbench(tester, registry);

        final count = enabled ? findsOneWidget : findsNothing;
        expect(find.byKey(WorkbenchShellPage.runRecoveryPromptKey), count);
        expect(find.byKey(WorkbenchShellPage.runRecoveryRetryButtonKey), count);
        expect(
          find.byKey(WorkbenchShellPage.runRecoveryDiscardButtonKey),
          count,
        );
        expect(find.text('检测到未完成的 AI 试写'), count);

        if (enabled) {
          await _shortcut(tester, LogicalKeyboardKey.keyK);
          await tester.enterText(
            find.descendant(
              of: find.byType(WorkbenchCommandPalette),
              matching: find.byType(TextField),
            ),
            '在右侧打开 AI',
          );
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(find.byKey(WorkbenchShellPage.toolWindowKey), findsOneWidget);
          expect(find.text('AI 试写'), findsOneWidget);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.byKey(WorkbenchShellPage.toolWindowKey), findsNothing);
        }
      });
    }

    for (final status in [
      StoryGenerationRunStatus.completed,
      StoryGenerationRunStatus.failed,
      StoryGenerationRunStatus.cancelled,
    ]) {
      testWidgets('does not prompt for restored ${status.name} runs', (
        tester,
      ) async {
        registry = ServiceRegistry();
        final runStorage = InMemoryStoryGenerationRunStorage();
        _registerWorkbenchStores(registry);
        await registry.resolve<AppSettingsStore>().setPluginEnabled(
          MultiAgentStoryStudioPlugin.pluginId,
          true,
        );
        workspaceStore = registry.resolve<AppWorkspaceStore>();
        workspaceStore.createProject(projectName: '终态恢复测试');
        await runStorage.save(
          StoryGenerationRunSnapshot(
            status: status,
            sceneId: 'terminal-scene',
            sceneLabel: '第 1 章 / 场景 01',
            headline: 'AI 试写终态',
            summary: '这轮生成已经结束。',
            stageSummary: status.name,
          ).toJson(),
          sceneScopeId: workspaceStore.currentSceneScopeId,
        );
        runStore = _registerStoryRunStore(registry, runStorage: runStorage);
        await runStore.ready;

        await _pumpWorkbench(tester, registry);

        expect(
          find.byKey(const ValueKey<String>('workbench-run-recovery-prompt')),
          findsNothing,
        );
        expect(find.text('检测到未完成的 AI 试写'), findsNothing);
      });
    }
  });

  group('WorkbenchShellPage focus-first writing', () {
    late ServiceRegistry registry;
    late AppWorkspaceStore workspace;
    late AppDraftStore drafts;
    late AppVersionStore versions;
    late _ControlledDraftStorage storage;
    late _ControlledVersionStorage versionStorage;
    late _WorkbenchLlmClient llmClient;

    setUp(() {
      registry = ServiceRegistry();
      storage = _ControlledDraftStorage();
      versionStorage = _ControlledVersionStorage();
      llmClient = _WorkbenchLlmClient();
      _registerWorkbenchStores(
        registry,
        draftStorage: storage,
        versionStorage: versionStorage,
        llmClient: llmClient,
      );
      workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '写作测试');
      workspace.createScene('第一场');
      workspace.createScene('晚潮');
      drafts = registry.resolve<AppDraftStore>();
      versions = registry.resolve<AppVersionStore>();
    });

    tearDown(() => registry.disposeAll());

    testWidgets('fits a narrow dark workbench and keeps text readable', (
      tester,
    ) async {
      await _pumpWorkbench(
        tester,
        registry,
        size: const Size(480, 720),
        theme: AppTheme.dark(),
      );
      expect(find.byTooltip('返回书架'), findsOneWidget);
      expect(find.byTooltip('故事上下文'), findsOneWidget);
      expect(find.byTooltip('AI 对话'), findsOneWidget);
      expect(find.byTooltip('更多工具'), findsOneWidget);
      await tester.tap(find.byTooltip('更多工具'));
      await tester.pumpAndSettle();
      expect(find.text('版本快照'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('作品资料'), findsNothing);
      expect(find.text('大纲'), findsNothing);
      final editorBackground = tester
          .widget<Material>(find.byKey(WorkbenchShellPage.editorPaneKey))
          .color!;
      final wordCount = tester.widget<Text>(find.text('0 字')).style!.color!;
      expect(
        _contrastRatio(wordCount, editorBackground),
        greaterThanOrEqualTo(4.5),
      );

      expect(find.text('AI 对话'), findsNothing);
      await tester.tap(find.byKey(WorkbenchShellPage.aiToolButtonKey));
      await tester.pumpAndSettle();
      expect(find.text('AI 对话'), findsOneWidget);
      final panelBackground = Color.alphaBlend(
        tester
            .widget<Material>(find.byKey(WorkbenchShellPage.toolWindowKey))
            .color!,
        editorBackground,
      );
      expect(find.text('配置 AI'), findsOneWidget);
      final titleText = tester.widget<Text>(find.text('AI 对话')).style!.color!;
      expect(
        _contrastRatio(titleText, panelBackground),
        greaterThanOrEqualTo(4.5),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps the editor measure while toggling the chapter drawer', (
      tester,
    ) async {
      await _pumpWorkbench(tester, registry);
      final field = find.byKey(WorkbenchShellPage.editorTextFieldKey);
      final drawer = find.byKey(WorkbenchShellPage.menuDrawerPanelKey);
      final toggle = find.byKey(WorkbenchShellPage.chapterListToggleKey);
      final measure = tester.getRect(field);
      expect(drawer, findsNothing);
      expect(find.byKey(WorkbenchShellPage.toolWindowKey), findsNothing);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(drawer, findsOneWidget);
      expect(find.text('新建章节'), findsOneWidget);
      expect(find.text('第 1 章'), findsOneWidget);
      expect(tester.getRect(field), measure);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(drawer, findsNothing);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);

      await _shortcut(tester, LogicalKeyboardKey.keyF, shift: true);
      expect(
        find.byKey(WorkbenchShellPage.editorSurfaceHeaderKey),
        findsNothing,
      );
      expect(find.byKey(WorkbenchShellPage.editorSurfaceMetaKey), findsNothing);
      expect(find.text('阅读模式'), findsNothing);
      expect(field, findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        find.byKey(WorkbenchShellPage.editorSurfaceHeaderKey),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);

      await _shortcut(tester, LogicalKeyboardKey.keyK);
      expect(find.byType(WorkbenchCommandPalette), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    });

    testWidgets(
      'highlights find matches and restores a snapshot from its diff',
      (tester) async {
        await _pumpWorkbench(tester, registry);
        final field = find.byKey(WorkbenchShellPage.editorTextFieldKey);
        final controller =
            tester.widget<TextField>(field).controller!
                as WorkbenchTextEditingController;
        await tester.enterText(field, '晚潮来，晚潮去。');
        await tester.pumpAndSettle();

        await _shortcut(tester, LogicalKeyboardKey.keyF);
        expect(find.byType(WorkbenchFindReplaceBar), findsOneWidget);
        await tester.enterText(find.widgetWithText(TextField, '在本章查找'), '晚潮');
        await tester.pumpAndSettle();
        final highlighted = controller.buildTextSpan(
          context: tester.element(field),
          withComposing: false,
        );
        expect(
          highlighted.children!.where(
            (span) => span.style?.backgroundColor != null,
          ),
          hasLength(2),
        );
        expect(find.text('1 / 2'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(WorkbenchFindReplaceBar), findsNothing);
        expect(
          controller
              .buildTextSpan(
                context: tester.element(field),
                withComposing: false,
              )
              .children,
          isNull,
        );

        await _shortcut(tester, LogicalKeyboardKey.keyS);
        expect(versions.entries.first.kind, VersionSnapshotKind.manual);
        expect(versions.entries.first.content, '晚潮来，晚潮去。');
        expect(find.text('已保存快照'), findsOneWidget);
        await _shortcut(tester, LogicalKeyboardKey.keyS);
        expect(find.text('当前正文与最近快照一致'), findsOneWidget);
        expect(
          versions.entries.where(
            (entry) => entry.kind == VersionSnapshotKind.manual,
          ),
          hasLength(1),
        );

        await tester.enterText(field, '黎明到了。');
        await tester.pumpAndSettle();
        await _shortcut(tester, LogicalKeyboardKey.keyH, shift: true);
        expect(find.byType(WorkbenchSnapshotDrawer), findsOneWidget);
        final snapshotTile = find
            .ancestor(of: find.text('手动快照'), matching: find.byType(Column))
            .first;
        await tester.tap(
          find.descendant(of: snapshotTile, matching: find.text('对比改动')),
        );
        await tester.pumpAndSettle();
        expect(find.text('版本对比'), findsOneWidget);
        await tester.tap(find.text('恢复此版本'));
        await tester.pumpAndSettle();
        expect(controller.text, '晚潮来，晚潮去。');
        expect(drafts.snapshot.text, controller.text);
        expect(versions.entries.first.kind, VersionSnapshotKind.restore);
        expect(versions.entries.first.content, '黎明到了。');
        expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      },
    );

    testWidgets('captures a recovery point before replacing all matches', (
      tester,
    ) async {
      await _pumpWorkbench(tester, registry);
      final field = find.byKey(WorkbenchShellPage.editorTextFieldKey);
      await tester.enterText(field, '晚潮来，晚潮去。');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      await _shortcut(tester, LogicalKeyboardKey.keyH);
      await tester.enterText(find.widgetWithText(TextField, '在本章查找'), '晚潮');
      await tester.enterText(find.widgetWithText(TextField, '替换为'), '海风');
      await tester.tap(find.text('全部替换'));
      await tester.pumpAndSettle();

      expect(drafts.snapshot.text, '海风来，海风去。');
      expect(versions.entries.first.kind, VersionSnapshotKind.restore);
      expect(versions.entries.first.label, '批量替换前快照');
      expect(versions.entries.first.content, '晚潮来，晚潮去。');

      await tester.pump(const Duration(milliseconds: 600));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await _openWritingMenu(tester);
      await tester.tap(find.textContaining(RegExp(r'^撤销 \(')));
      await tester.pumpAndSettle();
      expect(drafts.snapshot.text, '晚潮来，晚潮去。');
      await _openWritingMenu(tester);
      await tester.tap(find.textContaining(RegExp(r'^重做 \(')));
      await tester.pumpAndSettle();
      expect(drafts.snapshot.text, '海风来，海风去。');
    });

    testWidgets('waits for a saving draft before switching scenes', (
      tester,
    ) async {
      await _pumpWorkbench(tester, registry);
      final sceneId = workspace.currentScene.id;
      final scopeId = drafts.activeProjectId;
      storage.pending = Completer<void>();
      await tester.enterText(
        find.byKey(WorkbenchShellPage.editorTextFieldKey),
        '待写入正文',
      );
      await tester.pump();
      expect(find.text('保存中…'), findsOneWidget);
      expect(drafts.persistenceStatus, DraftPersistenceStatus.saving);

      await _shortcut(tester, LogicalKeyboardKey.arrowUp, alt: true);
      expect(workspace.currentScene.id, sceneId);
      expect(storage.flushCalls, 1);

      storage.pending!.complete();
      await tester.pumpAndSettle();
      expect(workspace.currentScene.id, isNot(sceneId));
      expect(await drafts.readTextForScope(scopeId), '待写入正文');
      expect(find.text('保存失败'), findsNothing);

      await _expectUndoDisabled(tester);
      final tail = '${'甲' * 299}👩‍💻';
      await tester.enterText(
        find.byKey(WorkbenchShellPage.editorTextFieldKey),
        '被截掉的开头$tail',
      );
      await tester.pumpAndSettle();
      await _shortcut(tester, LogicalKeyboardKey.arrowDown, alt: true);
      expect(workspace.currentScene.id, sceneId);
      expect(drafts.snapshot.text, '待写入正文');
      await _expectUndoDisabled(tester);
      await tester.tap(find.byTooltip('故事上下文'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('接续上文'));
      await tester.pumpAndSettle();
      expect(find.text(tail), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text(tail), findsNothing);
      expect(
        tester
            .widget<TextField>(
              find.byKey(WorkbenchShellPage.editorTextFieldKey),
            )
            .focusNode!
            .hasFocus,
        isTrue,
      );
    });

    testWidgets('releases the editor when flushing a pending draft throws', (
      tester,
    ) async {
      await _pumpWorkbench(tester, registry);
      final sceneId = workspace.currentScene.id;
      final field = find.byKey(WorkbenchShellPage.editorTextFieldKey);
      final pending = Completer<void>();
      storage.pending = pending;
      storage.flushError = StateError('测试刷新失败');
      await tester.enterText(field, '正在保存的稿件');
      await tester.pump();

      await _shortcut(tester, LogicalKeyboardKey.arrowUp, alt: true);
      expect(find.textContaining('测试刷新失败'), findsOneWidget);
      expect(tester.widget<TextField>(field).readOnly, isTrue);

      await tester.tap(find.text('留在本章'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).readOnly, isFalse);
      expect(workspace.currentScene.id, sceneId);

      pending.complete();
      await tester.pumpAndSettle();
      expect(drafts.snapshot.text, '正在保存的稿件');
    });

    testWidgets('keeps a failed draft until the author cancels or retries', (
      tester,
    ) async {
      await _pumpWorkbench(tester, registry);
      final sceneId = workspace.currentScene.id;
      final scopeId = drafts.activeProjectId;
      storage.fail = true;
      await tester.enterText(
        find.byKey(WorkbenchShellPage.editorTextFieldKey),
        '保留这一行',
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(drafts.persistenceStatus, DraftPersistenceStatus.failed);
      expect(find.text('保存失败'), findsOneWidget);

      await _shortcut(tester, LogicalKeyboardKey.arrowUp, alt: true);
      expect(find.text('正文保存失败'), findsOneWidget);
      expect(find.text('不保存，仍然离开'), findsOneWidget);
      expect(workspace.currentScene.id, sceneId);
      await tester.tap(find.text('留在本章'));
      await tester.pumpAndSettle();
      expect(drafts.snapshot.text, '保留这一行');
      expect(workspace.currentScene.id, sceneId);

      await _shortcut(tester, LogicalKeyboardKey.arrowUp, alt: true);
      storage.fail = false;
      await tester.tap(find.text('重试保存'));
      await tester.pumpAndSettle();
      expect(workspace.currentScene.id, isNot(sceneId));
      expect(await drafts.readTextForScope(scopeId), '保留这一行');
    });

    testWidgets('adds a selected passage to the lightweight AI assistant', (
      tester,
    ) async {
      await registry.resolve<AppSettingsStore>().save(
        providerName: '本地测试服务',
        baseUrl: 'http://127.0.0.1:3456/v1',
        model: 'test-model',
        apiKey: '',
        timeoutMs: 1000,
      );
      await _pumpWorkbench(tester, registry);
      final field = find.byKey(WorkbenchShellPage.editorTextFieldKey);
      await tester.enterText(field, '晚潮来到码头。');
      await tester.pumpAndSettle();

      expect(find.byKey(WorkbenchShellPage.toolWindowKey), findsOneWidget);
      expect(find.text('核对本场人物设定'), findsOneWidget);
      expect(find.text('改写'), findsNothing);
      expect(find.text('续写'), findsNothing);
      expect(find.textContaining('模拟摘要'), findsNothing);
      expect(find.text('启动多 Agent 试写'), findsNothing);
    });

    test('formats Chinese manuscript paragraphs and auto-indents newlines', () {
      const raw = '  第一段内容。  \r\n\r\n\r\n\u3000第二段内容。\n第三段。';
      final result = WorkbenchTextHelpers.formatChineseManuscriptWithSelection(
        raw,
        raw.indexOf('第二段'),
      );
      expect(
        result.text,
        '\u3000\u3000第一段内容。\n\n\n\u3000\u3000第二段内容。\n\u3000\u3000第三段。',
      );
      expect(result.text.substring(result.cursorOffset), startsWith('第二段内容。'));

      const formatter = ChineseParagraphIndentFormatter();
      const before = TextEditingValue(
        text: '第一段。',
        selection: TextSelection.collapsed(offset: 4),
      );
      const afterNewline = TextEditingValue(
        text: '第一段。\n',
        selection: TextSelection.collapsed(offset: 5),
      );
      final formatted = formatter.formatEditUpdate(before, afterNewline);
      expect(formatted.text, '第一段。\n\u3000\u3000');
      expect(formatted.selection, const TextSelection.collapsed(offset: 7));

      final blankAfterIndent = formatter.formatEditUpdate(
        const TextEditingValue(
          text: '第一段。\n\u3000\u3000',
          selection: TextSelection.collapsed(offset: 7),
        ),
        const TextEditingValue(
          text: '第一段。\n\u3000\u3000\n',
          selection: TextSelection.collapsed(offset: 8),
        ),
      );
      expect(blankAfterIndent.text, '第一段。\n\n');
    });

    testWidgets(
      'sends an editorial chat message with scene context and renders reply',
      (tester) async {
        await registry.resolve<AppSettingsStore>().save(
          providerName: '本地测试服务',
          baseUrl: 'http://127.0.0.1:3456/v1',
          model: 'test-model',
          apiKey: '',
          timeoutMs: 1000,
        );
        await _pumpWorkbench(tester, registry);
        await tester.enterText(
          find.byKey(WorkbenchShellPage.editorTextFieldKey),
          '山风吹过空屋。',
        );
        await tester.pumpAndSettle();
        final promptField = find.byKey(WorkbenchShellPage.aiPromptFieldKey);
        await tester.enterText(promptField, '这段氛围怎么加强？');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(WorkbenchShellPage.aiGenerateButtonKey));
        await tester.pumpAndSettle();

        expect(llmClient.requests, hasLength(1));
        final systemPrompt = llmClient.requests.single.messages.first.content;
        expect(systemPrompt, contains('写作编辑搭档'));
        expect(systemPrompt, isNot(contains('只输出最终改写结果')));
        final prompt = llmClient.requests.single.messages
            .map((message) => message.content)
            .join();
        expect(prompt, contains('山风吹过空屋。'));
        expect(prompt, contains('这段氛围怎么加强？'));
        expect(find.text('空屋只听得见风。'), findsOneWidget);
        expect(drafts.snapshot.text, '山风吹过空屋。');
      },
    );

    testWidgets(
      'editorial chat isolates scenes and surfaces auth failure without fake reply',
      (tester) async {
        await registry.resolve<AppSettingsStore>().save(
          providerName: '本地测试服务',
          baseUrl: 'http://127.0.0.1:3456/v1',
          model: 'test-model',
          apiKey: '',
          timeoutMs: 1000,
        );
        await _pumpWorkbench(tester, registry);

        llmClient.nextResult = const AppLlmChatResult.failure(
          failureKind: AppLlmFailureKind.unauthorized,
          detail: '401 invalid api key',
        );
        final promptField = find.byKey(WorkbenchShellPage.aiPromptFieldKey);
        await tester.enterText(promptField, '检查第二章逻辑');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(WorkbenchShellPage.aiGenerateButtonKey));
        await tester.pumpAndSettle();

        expect(find.textContaining('请求失败'), findsOneWidget);
        expect(find.text('重试'), findsOneWidget);
        expect(find.text('（模型未返回内容）'), findsNothing);
        expect(
          tester.widget<TextField>(promptField).controller!.text,
          '检查第二章逻辑',
        );

        llmClient.nextResult = const AppLlmChatResult.success(
          text: '建议补一句环境细节。',
        );
        await tester.tap(find.text('重试'));
        await tester.pumpAndSettle();
        expect(find.text('建议补一句环境细节。'), findsOneWidget);

        final firstScene = workspace.scenes.first;
        workspace.updateCurrentScene(
          sceneId: firstScene.id,
          recentLocation: firstScene.displayLocation,
        );
        await tester.pumpAndSettle();
        expect(find.text('建议补一句环境细节。'), findsNothing);
      },
    );

    testWidgets('requires an explicit discard to leave a failed draft route', (
      tester,
    ) async {
      await _pumpWorkbench(tester, registry, nested: true);
      final field = find.byKey(WorkbenchShellPage.editorTextFieldKey);
      storage.fail = true;
      await tester.enterText(field, '未写入的草稿');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      await Navigator.of(tester.element(field)).maybePop();
      await tester.pumpAndSettle();
      expect(find.text('正文保存失败'), findsOneWidget);
      expect(field, findsOneWidget);
      await tester.tap(find.text('不保存，仍然离开'));
      await tester.pumpAndSettle();
      expect(find.text('书架测试页'), findsOneWidget);
      expect(field, findsNothing);
    });

    testWidgets('command palette chapter switch returns focus to the editor', (
      tester,
    ) async {
      await _pumpWorkbench(tester, registry);
      final field = find.byKey(WorkbenchShellPage.editorTextFieldKey);
      await tester.enterText(field, '第二章正文。');
      await tester.pumpAndSettle();

      Future<void> switchTo(String title) async {
        await _shortcut(tester, LogicalKeyboardKey.keyK);
        await tester.enterText(
          find.descendant(
            of: find.byType(WorkbenchCommandPalette),
            matching: find.byType(TextField),
          ),
          title,
        );
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }

      await switchTo('第一场');
      expect(workspace.currentScene.title, '第一场');
      await switchTo('晚潮');
      expect(workspace.currentScene.title, '晚潮');

      final editor = tester.widget<TextField>(field);
      expect(editor.focusNode!.hasPrimaryFocus, isTrue);
      expect(FocusManager.instance.primaryFocus, same(editor.focusNode));
      expect(tester.testTextInput.hasAnyClients, isTrue);
      final controller = editor.controller!;
      tester.testTextInput.enterText('133');
      await tester.pump();
      expect(controller.text, contains('133'));
    });
  });

  testWidgets(
    'saving an earlier draft flags saved later prose until completion',
    (tester) async {
      final registry = ServiceRegistry();
      addTearDown(registry.disposeAll);
      final storage = InMemoryAppDraftStorage();
      _registerWorkbenchStores(registry, draftStorage: storage);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final project = workspace.createProject(projectName: '后文复核测试');
      workspace.renameCurrentScene('交接');
      final earlier = workspace.currentScene;
      workspace.createScene('追查', selectNewScene: false);
      final later = workspace.scenes.last;
      workspace.createScene('待起草', selectNewScene: false);
      await storage.save({
        'text': '柳溪留着手机。',
      }, projectId: '${project.id}::${earlier.id}');
      await storage.save({
        'text': '次日，柳溪把手机交出去。',
      }, projectId: '${project.id}::${later.id}');
      await _pumpWorkbench(tester, registry);

      await tester.enterText(
        find.byKey(WorkbenchShellPage.editorTextFieldKey),
        '方微收起手机。',
      );
      await tester.pumpAndSettle();
      final generation = registry.resolve<StoryGenerationStore>();
      expect(generation.snapshot.downstreamReviewSceneIds, {later.id});
      await tester.tap(find.byKey(WorkbenchShellPage.chapterListToggleKey));
      await tester.pumpAndSettle();
      expect(find.textContaining('前文已改，待复核'), findsOneWidget);
      await tester.tap(find.text('追查'));
      await tester.pumpAndSettle();

      await _shortcut(tester, LogicalKeyboardKey.keyK);
      await tester.enterText(
        find.descendant(
          of: find.byType(WorkbenchCommandPalette),
          matching: find.byType(TextField),
        ),
        '标为已精校定稿',
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        workspace.currentScene.writingStatus,
        SceneWritingStatus.completed,
      );
      expect(generation.snapshot.downstreamReviewSceneIds, isEmpty);
    },
  );

  testWidgets('restores, saves and flushes the last writing position', (
    tester,
  ) async {
    final registry = ServiceRegistry();
    addTearDown(registry.disposeAll);
    _registerWorkbenchStores(registry);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '写作位置测试');
    workspace.renameCurrentScene('第一场');
    final first = workspace.currentScene;
    workspace.createScene('第二场', selectNewScene: false);
    final longText = List.generate(
      80,
      (index) => '第${index + 1}段，旧港的潮声漫过石阶，船灯在雾里忽明忽暗。',
    ).join('\n');

    await _pumpWorkbench(tester, registry);
    final editorFinder = find.byKey(WorkbenchShellPage.editorTextFieldKey);
    await tester.enterText(editorFinder, longText);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final field = tester.widget<TextField>(editorFinder);
    final controller = field.controller!;
    final scroll = field.scrollController!;
    expect(scroll.position.maxScrollExtent, greaterThan(220));

    controller.selection = const TextSelection.collapsed(offset: 450);
    scroll.jumpTo(180);
    await tester.pump(const Duration(milliseconds: 400));
    expect(workspace.writingPositionForScene(first.id)?.caretOffset, 450);
    expect(
      workspace.writingPositionForScene(first.id)?.scrollOffset,
      closeTo(180, 1),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await _pumpWorkbench(tester, registry);
    await tester.pumpAndSettle();
    final restoredField = tester.widget<TextField>(editorFinder);
    expect(restoredField.controller!.selection.baseOffset, 450);
    expect(restoredField.controller!.selection.extentOffset, 450);
    expect(restoredField.scrollController!.offset, closeTo(180, 1));

    restoredField.controller!.selection = const TextSelection.collapsed(
      offset: 520,
    );
    restoredField.scrollController!.jumpTo(210);
    await tester.tap(find.byKey(WorkbenchShellPage.chapterListToggleKey));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(WorkbenchShellPage.menuDrawerPanelKey),
        matching: find.text('第二场'),
      ),
    );
    await tester.pumpAndSettle();
    expect(workspace.currentScene.title, '第二场');
    expect(workspace.writingPositionForScene(first.id)?.caretOffset, 520);
    expect(
      workspace.writingPositionForScene(first.id)?.scrollOffset,
      closeTo(210, 1),
    );

    await tester.tap(find.byKey(WorkbenchShellPage.chapterListToggleKey));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(WorkbenchShellPage.menuDrawerPanelKey),
        matching: find.text('第一场'),
      ),
    );
    await tester.pumpAndSettle();
    final backField = tester.widget<TextField>(editorFinder);
    expect(backField.controller!.selection.baseOffset, 520);
    expect(backField.scrollController!.offset, closeTo(210, 1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('new chapter matches detailed outline and toggles pinned card', (
    tester,
  ) async {
    final registry = ServiceRegistry();
    addTearDown(registry.disposeAll);
    _registerWorkbenchStores(registry);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '细纲固定显示测试');
    workspace.createWorldNode();
    final node = workspace.worldNodes.single;
    workspace.updateWorldNode(
      nodeId: node.id,
      title: '第 3 章 归航',
      type: '细纲',
      summary: '- 分组：第二卷\n归航当天，主角回到旧港。\n- 分组说明：终局卷',
    );

    await _pumpWorkbench(tester, registry);
    await tester.tap(find.byKey(WorkbenchShellPage.chapterListToggleKey));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, '新建章节'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(WorkbenchShellPage.sceneTitleFieldKey),
      '第三章 归航',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '创建并写作'));
    await tester.pumpAndSettle();

    final scene = workspace.currentScene;
    expect(scene.title, '第三章 归航');
    expect(scene.summary, '归航当天，主角回到旧港。');
    expect(workspace.pinnedOutlineNodeIdForScene(scene.id), node.id);
    expect(find.byKey(WorkbenchShellPage.pinnedOutlineCardKey), findsOneWidget);
    expect(find.text('本章细纲 · 第 3 章 归航'), findsOneWidget);
    expect(find.text('归航当天，主角回到旧港。'), findsOneWidget);
    expect(find.textContaining('分组说明'), findsNothing);

    final toggle = find.byKey(WorkbenchShellPage.pinnedOutlineToggleKey);
    expect(toggle, findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(workspace.pinnedOutlineNodeIdForScene(scene.id), isNull);
    expect(find.byKey(WorkbenchShellPage.pinnedOutlineCardKey), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(workspace.pinnedOutlineNodeIdForScene(scene.id), node.id);
    expect(find.byKey(WorkbenchShellPage.pinnedOutlineCardKey), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('writing menu opens export page with backup scope summary', (
    tester,
  ) async {
    registerAppRoutes();
    final registry = ServiceRegistry();
    addTearDown(registry.disposeAll);
    _registerWorkbenchStores(registry);
    registry.resolve<AppWorkspaceStore>().createProject(projectName: '导出入口测试');

    await _pumpWorkbench(tester, registry);
    await _openWritingMenu(tester);
    await tester.tap(find.text('导出与备份'));
    await tester.pumpAndSettle();
    expect(find.byKey(ProjectImportExportPage.titleKey), findsOneWidget);
    expect(
      find.byKey(ProjectImportExportPage.exportBackupScopeCardKey),
      findsOneWidget,
    );
    expect(find.text('导出与备份范围'), findsOneWidget);
    await tester.tap(
      find.byKey(ProjectImportExportPage.exportBackupScopeCardKey),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('不会定时执行'), findsOneWidget);
    expect(find.textContaining('最多保留最近 10 份'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'editing draft clears stale pending return anchor and allows position save',
    (tester) async {
      AppNavigator.register(
        AppRoutes.settings,
        (context, _) => const Scaffold(body: Text('测试设置页')),
      );
      addTearDown(registerAppRoutes);
      final registry = ServiceRegistry();
      addTearDown(registry.disposeAll);
      _registerWorkbenchStores(registry);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '返回锚点测试');
      workspace.createScene('测试场景');
      final scene = workspace.currentScene;
      final draftStore = registry.resolve<AppDraftStore>();
      await draftStore.updateTextAndPersist('原始正文内容');
      await _pumpWorkbench(tester, registry);

      final field = find.byKey(WorkbenchShellPage.editorTextFieldKey);
      final controller = tester.widget<TextField>(field).controller!;
      controller.selection = const TextSelection.collapsed(offset: 5);
      await tester.pump(const Duration(milliseconds: 350));
      expect(workspace.writingPositionForScene(scene.id)?.caretOffset, 5);

      await _openWritingMenu(tester);
      await tester.tap(find.widgetWithText(PopupMenuItem<VoidCallback>, '设置'));
      await tester.pumpAndSettle();
      expect(find.text('测试设置页'), findsOneWidget);

      await draftStore.updateTextAndPersist('改写');
      await tester.pump();
      expect(controller.text, '改写');

      Navigator.of(tester.element(find.text('测试设置页'))).pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('原始正文内容'), findsNothing);
      expect(controller.text, '改写');
      expect(workspace.writingPositionForScene(scene.id)?.caretOffset, 2);
    },
  );

  testWidgets(
    'returning to a scene keeps the pending return anchor while draft restore is in flight',
    (tester) async {
      AppNavigator.register(
        AppRoutes.settings,
        (context, _) => const Scaffold(body: Text('测试设置页')),
      );
      addTearDown(registerAppRoutes);
      final storage = _ControlledDraftStorage();
      final registry = ServiceRegistry();
      addTearDown(registry.disposeAll);
      _registerWorkbenchStores(registry, draftStorage: storage);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draftStore = registry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '返回锚点恢复测试');
      workspace.createScene('场景甲', reusePlaceholder: false);
      final sceneA = workspace.currentScene;
      await draftStore.updateTextAndPersist('场景甲正文内容');
      workspace.createScene('场景乙', reusePlaceholder: false);
      final sceneB = workspace.currentScene;
      await draftStore.updateTextAndPersist('场景乙正文内容');
      final scopeA = '${workspace.currentProjectId}::${sceneA.id}';
      final scopeB = '${workspace.currentProjectId}::${sceneB.id}';
      workspace.updateCurrentScene(
        sceneId: sceneA.id,
        recentLocation: sceneA.displayLocation,
      );
      await tester.pump();
      await _pumpWorkbench(tester, registry);

      final field = find.byKey(WorkbenchShellPage.editorTextFieldKey);
      final controller = tester.widget<TextField>(field).controller!;
      expect(controller.text, '场景甲正文内容');
      controller.selection = const TextSelection.collapsed(offset: 7);
      await tester.pump(const Duration(milliseconds: 350));

      await _openWritingMenu(tester);
      await tester.tap(find.widgetWithText(PopupMenuItem<VoidCallback>, '设置'));
      await tester.pumpAndSettle();
      expect(find.text('测试设置页'), findsOneWidget);

      workspace.updateCurrentScene(
        sceneId: sceneB.id,
        recentLocation: sceneB.displayLocation,
      );
      await tester.pumpAndSettle();
      expect(draftStore.activeProjectId, scopeB);
      expect(draftStore.snapshot.text, '场景乙正文内容');

      storage.configureLoadGate(projectId: scopeA, allowedLoads: 1);
      Navigator.of(tester.element(find.text('测试设置页'))).pop();
      await tester.pumpAndSettle();
      await storage.blockedLoadStarted!.future.timeout(
        const Duration(seconds: 2),
      );
      expect(draftStore.isRestoring, isTrue);
      expect(draftStore.snapshot.text, isEmpty);
      expect(controller.text, isEmpty);

      storage.loadGate!.complete();
      await tester.pumpAndSettle();
      expect(draftStore.isRestoring, isFalse);
      expect(draftStore.snapshot.text, '场景甲正文内容');
      expect(controller.text, '场景甲正文内容');
      expect(controller.selection.baseOffset, 7);
      expect(controller.selection.extentOffset, 7);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

Future<void> _pumpWorkbench(
  WidgetTester tester,
  ServiceRegistry registry, {
  bool nested = false,
  Size size = const Size(1280, 820),
  ThemeData? theme,
  Widget home = const WorkbenchShellPage(),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [serviceRegistryProvider.overrideWithValue(registry)],
      child: MaterialApp(
        theme: theme ?? AppTheme.light(),
        initialRoute: nested ? '/workbench' : '/',
        routes: {'/workbench': (_) => const WorkbenchShellPage()},
        home: nested ? const Scaffold(body: Text('书架测试页')) : home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _shortcut(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
  bool alt = false,
}) async {
  final modifiers = [
    LogicalKeyboardKey.controlLeft,
    if (shift) LogicalKeyboardKey.shiftLeft,
    if (alt) LogicalKeyboardKey.altLeft,
  ];
  for (final modifier in modifiers) {
    await tester.sendKeyDownEvent(modifier);
  }
  await tester.sendKeyEvent(key);
  for (final modifier in modifiers.reversed) {
    await tester.sendKeyUpEvent(modifier);
  }
  await tester.pumpAndSettle();
}

double _contrastRatio(Color first, Color second) {
  final a = first.computeLuminance() + 0.05;
  final b = second.computeLuminance() + 0.05;
  return a > b ? a / b : b / a;
}

Future<void> _openWritingMenu(WidgetTester tester) async {
  await tester.tap(find.byTooltip('更多'));
  await tester.pumpAndSettle();
}

Future<void> _expectUndoDisabled(WidgetTester tester) async {
  await _openWritingMenu(tester);
  final undo = find.widgetWithText(
    PopupMenuItem<VoidCallback>,
    defaultTargetPlatform == TargetPlatform.macOS ? '撤销 (⌘Z)' : '撤销 (Ctrl+Z)',
  );
  expect(tester.widget<PopupMenuItem<VoidCallback>>(undo).enabled, isFalse);
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

class _ControlledDraftStorage extends InMemoryAppDraftStorage
    implements ProjectStorageFlushable {
  Completer<void>? pending;
  bool fail = false;
  int flushCalls = 0;
  Object? flushError;
  String? gatedProjectId;
  int allowedGatedLoads = 0;
  int _gatedLoadsSeen = 0;
  Completer<void>? loadGate;
  Completer<void>? blockedLoadStarted;

  void configureLoadGate({
    required String projectId,
    required int allowedLoads,
  }) {
    gatedProjectId = projectId;
    allowedGatedLoads = allowedLoads;
    _gatedLoadsSeen = 0;
    loadGate = Completer<void>();
    blockedLoadStarted = Completer<void>();
  }

  @override
  Future<Map<String, Object?>?> load({required String projectId}) async {
    if (projectId == gatedProjectId) {
      _gatedLoadsSeen++;
      if (_gatedLoadsSeen > allowedGatedLoads) {
        final blocked = blockedLoadStarted;
        if (blocked != null && !blocked.isCompleted) blocked.complete();
        await loadGate!.future;
      }
    }
    return super.load(projectId: projectId);
  }

  @override
  Future<void> save(
    Map<String, Object?> data, {
    required String projectId,
  }) async {
    if (fail) throw StateError('test draft write failed');
    await pending?.future;
    await super.save(data, projectId: projectId);
  }

  @override
  Future<void> flush() async {
    flushCalls++;
    if (flushError case final error?) throw error;
  }
}

class _ControlledVersionStorage extends InMemoryAppVersionStorage {
  bool fail = false;

  @override
  Future<void> save(
    Map<String, Object?> data, {
    required String projectId,
  }) async {
    if (fail) throw StateError('测试恢复点保存失败');
    await super.save(data, projectId: projectId);
  }
}

class _WorkbenchLlmClient implements AppLlmClient {
  final requests = <AppLlmChatRequest>[];
  AppLlmChatResult? nextResult;

  @override
  Future<AppLlmChatResult> chat(AppLlmChatRequest request) async {
    requests.add(request);
    final override = nextResult;
    nextResult = null;
    return override ?? const AppLlmChatResult.success(text: '空屋只听得见风。');
  }

  @override
  Stream<String> chatStream(AppLlmChatRequest request) async* {
    requests.add(request);
    yield '空屋只听得见风。';
  }
}

class _MemoryEventLogStorage implements AppEventLogStorage {
  @override
  Future<void> write(AppEventLogEntry entry) async {}
}

void _registerWorkbenchStores(
  ServiceRegistry registry, {
  AppDraftStorage? draftStorage,
  AppVersionStorage? versionStorage,
  AppLlmClient? llmClient,
}) {
  final eventBus = AppEventBus();
  final eventLog = AppEventLog(storage: _MemoryEventLogStorage());
  final workspaceStore = AppWorkspaceStore(
    storage: InMemoryAppWorkspaceStorage(),
    eventBus: eventBus,
  );
  final settingsStore = AppSettingsStore(
    storage: InMemoryAppSettingsStorage(),
    llmClient: llmClient,
    eventLog: eventLog,
  );
  final draftStore = AppDraftStore(
    storage: draftStorage ?? InMemoryAppDraftStorage(),
    workspaceStore: workspaceStore,
    eventBus: eventBus,
  );
  final versionStore = AppVersionStore(
    storage: versionStorage ?? InMemoryAppVersionStorage(),
    workspaceStore: workspaceStore,
  );
  final historyStore = AppAiHistoryStore(
    storage: InMemoryAppAiHistoryStorage(),
    workspaceStore: workspaceStore,
  );
  final sceneContextStore = AppSceneContextStore(
    storage: InMemoryAppSceneContextStorage(),
    workspaceStore: workspaceStore,
  );
  final generationStore = StoryGenerationStore(
    storage: InMemoryStoryGenerationStorage(),
    workspaceStore: workspaceStore,
  );
  final outlineStore = StoryOutlineStore(
    storage: InMemoryStoryOutlineStorage(),
    workspaceStore: workspaceStore,
  );
  final authorFeedbackStore = AuthorFeedbackStore(
    storage: InMemoryAuthorFeedbackStorage(),
    workspaceStore: workspaceStore,
  );
  final reviewTaskStore = ReviewTaskStore(
    storage: InMemoryReviewTaskStorage(),
    workspaceStore: workspaceStore,
  );
  registry
    ..registerSingleton<AppEventBus>(eventBus)
    ..registerSingleton<AppEventLog>(eventLog)
    ..registerSingleton<AppWorkspaceStore>(workspaceStore)
    ..registerSingleton<AppSettingsStore>(settingsStore)
    ..registerSingleton<AppDraftStore>(draftStore)
    ..registerSingleton<AppVersionStore>(versionStore)
    ..registerSingleton<AppAiHistoryStore>(historyStore)
    ..registerSingleton<AppSceneContextStore>(sceneContextStore)
    ..registerSingleton<StoryGenerationStore>(generationStore)
    ..registerSingleton<StoryOutlineStore>(outlineStore)
    ..registerSingleton<AuthorFeedbackStore>(authorFeedbackStore)
    ..registerSingleton<ReviewTaskStore>(reviewTaskStore);
}

StoryGenerationRunStore _registerStoryRunStore(
  ServiceRegistry registry, {
  required StoryGenerationRunStorage runStorage,
}) {
  final runStore = StoryGenerationRunStore(
    settingsStore: registry.resolve<AppSettingsStore>(),
    workspaceStore: registry.resolve<AppWorkspaceStore>(),
    generationStore: registry.resolve<StoryGenerationStore>(),
    sceneContextStore: registry.resolve<AppSceneContextStore>(),
    outlineStore: registry.resolve<StoryOutlineStore>(),
    authorFeedbackStore: registry.resolve<AuthorFeedbackStore>(),
    storage: runStorage,
  );
  registry.registerSingleton<StoryGenerationRunStore>(runStore);
  return runStore;
}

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
import 'package:novel_writer/app/plugins/workbench_plugin_host.dart';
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
import 'package:novel_writer/features/review_tasks/data/review_task_storage.dart';
import 'package:novel_writer/features/review_tasks/data/review_task_store.dart';
import 'package:novel_writer/features/story_generation/plugin/multi_agent_story_studio_plugin.dart';
import 'package:novel_writer/features/workbench/editor/workbench_editor_controller.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_ai_review_dialog.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_command_palette.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_find_replace_bar.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_shell_page.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_snapshot_drawer.dart';

void main() {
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
          await registry.resolve<WorkbenchPluginHost>().setPluginEnabled(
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
            '在右侧打开多 Agent',
          );
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(find.byKey(WorkbenchShellPage.toolWindowKey), findsOneWidget);
          expect(find.text('多 Agent 试写'), findsOneWidget);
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
        await registry.resolve<WorkbenchPluginHost>().setPluginEnabled(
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
      expect(find.byTooltip('AI 写作助手'), findsOneWidget);
      expect(find.byTooltip('版本恢复点'), findsOneWidget);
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

      await tester.tap(find.byKey(WorkbenchShellPage.aiToolButtonKey));
      await tester.pumpAndSettle();
      expect(find.text('AI 写作助手'), findsOneWidget);
      final panelBackground = Color.alphaBlend(
        tester
            .widget<Material>(find.byKey(WorkbenchShellPage.toolWindowKey))
            .color!,
        editorBackground,
      );
      final settingsButton = find.text('前往设置');
      final buttonStyle = TextButtonTheme.of(
        tester.element(settingsButton),
      ).style!;
      final buttonText = buttonStyle.foregroundColor!.resolve({})!;
      expect(
        _contrastRatio(buttonText, panelBackground),
        greaterThanOrEqualTo(5),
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
        expect(find.text('已保存恢复点'), findsOneWidget);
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
            .ancestor(of: find.text('手动恢复点'), matching: find.byType(Column))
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
      expect(versions.entries.first.label, '批量替换前恢复点');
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

      await tester.tap(find.text('取消'));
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
      expect(find.text('放弃离开'), findsOneWidget);
      expect(workspace.currentScene.id, sceneId);
      await tester.tap(find.text('取消'));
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
      tester.widget<TextField>(field).controller!.selection =
          const TextSelection(baseOffset: 0, extentOffset: 2);
      await tester.tap(find.byKey(WorkbenchShellPage.aiToolButtonKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(WorkbenchShellPage.aiAddSelectionButtonKey));
      await tester.pumpAndSettle();

      expect(find.text('片段 1'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(WorkbenchShellPage.toolWindowKey),
          matching: find.text('晚潮'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('模拟摘要'), findsNothing);
      expect(find.byKey(WorkbenchShellPage.runSnapshotPanelKey), findsNothing);
    });

    testWidgets(
      'reviews a single AI request and allows retry after a snapshot failure',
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
        await tester.tap(find.byKey(WorkbenchShellPage.aiToolButtonKey));
        await tester.pumpAndSettle();
        final generate = find.byKey(WorkbenchShellPage.aiGenerateButtonKey);
        expect(tester.widget<FilledButton>(generate).onPressed, isNotNull);
        await tester.showKeyboard(
          find.byKey(WorkbenchShellPage.aiPromptFieldKey),
        );
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pumpAndSettle();

        expect(find.text('AI 修改确认'), findsOneWidget);
        expect(llmClient.requests, hasLength(1));
        final prompt = llmClient.requests.single.messages
            .map((message) => message.content)
            .join();
        expect(prompt, contains('山风吹过空屋。'));
        expect(prompt, isNot(contains('夜雨还没有停。')));
        expect(drafts.snapshot.text, '山风吹过空屋。');
        final dialog = find.byType(WorkbenchAiReviewDialog);
        expect(
          find.descendant(of: dialog, matching: find.text('调整语气与节奏')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: dialog,
            matching: find.textContaining('本地测试服务 · test-model'),
          ),
          findsNothing,
        );
        await tester.tap(find.text('请求详情'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: dialog,
            matching: find.textContaining('本地测试服务 · test-model'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byType(Checkbox));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, '接受变更'))
              .onPressed,
          isNull,
        );
        await tester.tap(find.byType(Checkbox));
        await tester.pumpAndSettle();

        versionStorage.fail = true;
        await tester.tap(find.text('接受变更'));
        await tester.pumpAndSettle();
        expect(find.textContaining('测试恢复点保存失败'), findsOneWidget);
        expect(drafts.snapshot.text, '山风吹过空屋。');
        expect(versions.entries, isEmpty);

        versionStorage.fail = false;
        await tester.tap(find.text('接受变更'));
        await tester.pumpAndSettle();
        expect(find.text('AI 修改确认'), findsNothing);
        expect(drafts.snapshot.text, '空屋只听得见风。');
        expect(versions.entries.first.content, drafts.snapshot.text);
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
      await tester.tap(find.text('放弃离开'));
      await tester.pumpAndSettle();
      expect(find.text('书架测试页'), findsOneWidget);
      expect(field, findsNothing);
    });
  });
}

Future<void> _pumpWorkbench(
  WidgetTester tester,
  ServiceRegistry registry, {
  bool nested = false,
  Size size = const Size(1280, 820),
  ThemeData? theme,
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
        home: nested
            ? const Scaffold(body: Text('书架测试页'))
            : const WorkbenchShellPage(),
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
  await tester.tap(find.byTooltip('更多写作操作'));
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

  @override
  Future<AppLlmChatResult> chat(AppLlmChatRequest request) async {
    requests.add(request);
    return const AppLlmChatResult.success(text: '空屋只听得见风。');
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
  final pluginHost = WorkbenchPluginHost(
    settingsStore: settingsStore,
    registry: registry,
    plugins: [MultiAgentStoryStudioPlugin()],
  );
  registry.registerSingleton<WorkbenchPluginHost>(pluginHost);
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

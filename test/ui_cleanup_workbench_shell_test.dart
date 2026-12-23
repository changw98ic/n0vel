import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/events/app_event_bus.dart';
import 'package:novel_writer/app/state/app_draft_storage.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/desktop_theme.dart';
import 'package:novel_writer/features/story_generation/data/character_memory_delta_models.dart';
import 'package:novel_writer/features/story_generation/data/narrative_arc_models.dart';
import 'package:novel_writer/features/story_generation/data/narrative_continuity_verifier.dart';
import 'package:novel_writer/features/story_generation/domain/memory_models.dart';
import 'package:novel_writer/features/workbench/data/chapter_quality_report_store.dart';
import 'package:novel_writer/features/workbench/data/quick_mark_store.dart';
import 'package:novel_writer/features/workbench/data/story_context_index_service.dart';
import 'package:novel_writer/features/workbench/data/workbench_ai_controller.dart';
import 'package:novel_writer/features/workbench/domain/chapter_quality_report_models.dart';
import 'package:novel_writer/features/workbench/domain/quick_mark_models.dart';
import 'package:novel_writer/features/workbench/domain/story_context_models.dart';
import 'package:novel_writer/features/workbench/editor/workbench_editor_controller.dart';
import 'package:novel_writer/features/workbench/editor/workbench_editor_models.dart';
import 'package:novel_writer/features/workbench/editor/workbench_editor_view.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_shell_page.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_snapshot_drawer.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_story_context_drawer.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_tool_window_panel.dart';

import 'test_support/test_registry.dart';

const _character = ContextEntityCard(
  id: 'lin',
  kind: ContextEntityKind.character,
  title: '林舟',
  subtitle: '渡船船工',
  provenance: ContextEntityProvenance(
    sourceSceneLabel: '旧港渡口',
    kind: ContextProvenanceKind.committedProse,
    conflictNote: '设定称钥匙已归还，正文仍由林舟持有',
  ),
  summary: '林舟接下了最后一趟渡船。',
  heldProps: ['铜钥匙'],
  relatedForeshadowing: ['船票背面的符号'],
  details: ['夜间当值', '怕黑'],
);

const _story = PointInTimeStoryContext(
  sceneId: 'return',
  sceneIndex: 2,
  entities: [_character],
);

const _readySettings = AppSettingsSnapshot(
  providerName: '本地模型',
  baseUrl: 'http://127.0.0.1:3456/v1',
  model: 'test-model',
  apiKey: 'fixture-key',
  maxConcurrentRequests: 2,
  maxTokens: 4096,
  hasApiKey: true,
  themePreference: AppThemePreference.light,
);

class _FailingDraftStorage extends InMemoryAppDraftStorage {
  bool failWrites = false;

  @override
  Future<void> save(
    Map<String, Object?> data, {
    required String projectId,
  }) async {
    if (failWrites) throw StateError('测试保存失败');
    await super.save(data, projectId: projectId);
  }
}

class _FlakyTailDraftStorage extends InMemoryAppDraftStorage {
  bool failing = false;
  String? failingScope;
  String? gateScope;
  Completer<void>? nextLoadGate;

  @override
  Future<Map<String, Object?>?> load({required String projectId}) async {
    if (failing && projectId == failingScope) {
      throw StateError('测试上一场读取失败');
    }
    if (gateScope == projectId && nextLoadGate != null) {
      final gate = nextLoadGate!;
      nextLoadGate = null;
      await gate.future;
    }
    return super.load(projectId: projectId);
  }
}

class _ControllableStoryContextService extends StoryContextIndexService {
  bool fail = false;
  String errorMessage = '测试上下文读取失败';
  int attempts = 0;

  @override
  PointInTimeStoryContext buildPointInTimeContext({
    required List<SceneRecord> orderedScenes,
    required String targetSceneId,
    required List<CharacterRecord> characters,
    required List<CharacterRelationRecord> relations,
    required List<WorldNodeRecord> worldNodes,
    required List<NarrativeContinuityLedgerEntry> committedPropsUpToScene,
    required List<CharacterMemoryDelta> committedMemoriesUpToScene,
    required List<Foreshadowing> foreshadowings,
    required List<ChapterSummary> priorSummaries,
    Map<String, String> memorySourceSceneIds = const {},
    Map<String, int> sceneConfirmedAtMs = const {},
    Set<String> authorForeshadowingIds = const {},
    String currentSceneText = '',
  }) {
    attempts++;
    if (fail) throw StateError(errorMessage);
    return super.buildPointInTimeContext(
      orderedScenes: orderedScenes,
      targetSceneId: targetSceneId,
      characters: characters,
      relations: relations,
      worldNodes: worldNodes,
      committedPropsUpToScene: committedPropsUpToScene,
      committedMemoriesUpToScene: committedMemoriesUpToScene,
      foreshadowings: foreshadowings,
      priorSummaries: priorSummaries,
      memorySourceSceneIds: memorySourceSceneIds,
      sceneConfirmedAtMs: sceneConfirmedAtMs,
      authorForeshadowingIds: authorForeshadowingIds,
      currentSceneText: currentSceneText,
    );
  }
}

ServiceRegistry _newRegistry({AppDraftStorage? draftStorage}) {
  final registry = createTestRegistry();
  addTearDown(registry.disposeAll);
  if (draftStorage != null) {
    registry.registerFactory<AppDraftStore>(
      (r) => AppDraftStore(
        storage: draftStorage,
        workspaceStore: r.resolve<AppWorkspaceStore>(),
        eventBus: r.resolve<AppEventBus>(),
      ),
    );
  }
  return registry;
}

Future<
  ({
    AppWorkspaceStore workspace,
    AppDraftStore draftStore,
    SceneRecord first,
    SceneRecord second,
  })
>
_seedTwoScenes(
  ServiceRegistry registry, {
  String firstText = '第一章正文',
  String secondText = '第二章正文',
}) async {
  final workspace = registry.resolve<AppWorkspaceStore>();
  workspace.createProject(projectName: '界面清理测试');
  workspace.createScene('第一章', chapterLabel: '第 1 章 / 场景 01');
  final first = workspace.currentScene;
  final draftStore = registry.resolve<AppDraftStore>();
  await draftStore.updateTextAndPersist(firstText);
  workspace.createScene(
    '第二章',
    chapterLabel: '第 2 章 / 场景 01',
    reusePlaceholder: false,
  );
  final second = workspace.currentScene;
  await draftStore.updateTextAndPersist(secondText);
  return (
    workspace: workspace,
    draftStore: draftStore,
    first: first,
    second: second,
  );
}

Future<void> _pumpShell(
  WidgetTester tester,
  ServiceRegistry registry, {
  StoryContextIndexService? storyContextService,
}) async {
  tester.view.physicalSize = const Size(1280, 820);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        serviceRegistryProvider.overrideWithValue(registry),
        if (storyContextService != null)
          storyContextIndexServiceProvider.overrideWithValue(
            storyContextService,
          ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const WorkbenchShellPage(),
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

Widget _drawerHost(Widget child) => MaterialApp(
  theme: AppTheme.light(),
  home: Scaffold(body: Center(child: child)),
);

ToolWindowPanel _aiPanel({
  required bool canGenerateAi,
  required TextEditingController promptController,
  required FocusNode promptFocusNode,
  void Function(String? prompt, {bool enableWebSearch})? onSendChatMessage,
  VoidCallback? onClearChat,
  List<EditorialChatMessage> chatMessages = const [],
  bool isGeneratingAi = false,
  bool settingsHasPersistenceIssue = false,
  List<String> learnedRules = const [],
  Key? key,
}) => ToolWindowPanel(
  key: key,
  activePanel: WorkbenchToolPanel.ai,
  settings: _readySettings,
  settingsFeedback: const AppSettingsFeedback(),
  settingsHasPersistenceIssue: settingsHasPersistenceIssue,
  canGenerateAi: canGenerateAi,
  isGeneratingAi: isGeneratingAi,
  diagnosticReport: null,
  aiToolMode: AiToolMode.rewrite,
  historyEntries: const [],
  aiPromptController: promptController,
  onRetrySecureStore: () async {},
  draftText: '',
  selectionDrafts: const [],
  onSelectAiMode: (_) {},
  onAddCurrentSelection: () {},
  onRemoveSelection: (_) {},
  onGenerateAiSuggestion: () {},
  onReplayAiHistory: (_) {},
  onDeleteAiHistoryEntry: (_) {},
  onOpenSettings: () {},
  aiPromptFocusNode: promptFocusNode,
  chatMessages: chatMessages,
  learnedRules: learnedRules,
  onSendChatMessage: onSendChatMessage,
  onClearChat: onClearChat,
);

void main() {
  testWidgets(
    'editor body width follows typography maxWidth in standard and deep focus',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final isDeep in [false, true]) {
        final controller = WorkbenchTextEditingController(text: '正文内容。');
        final focusNode = FocusNode();
        final scrollController = ScrollController();
        addTearDown(controller.dispose);
        addTearDown(focusNode.dispose);
        addTearDown(scrollController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: SizedBox(
                width: 1280,
                height: 600,
                child: WorkbenchEditor(
                  controller: controller,
                  focusNode: focusNode,
                  scrollController: scrollController,
                  typography: EditorTypographyConfig(maxWidth: 600),
                  hintText: '开始写作',
                  expandToFullCanvas: true,
                  isDeepFocus: isDeep,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final fieldRect = tester.getRect(find.byType(TextField));
        expect(
          fieldRect.width,
          moreOrLessEquals(600, epsilon: 0.5),
          reason: 'isDeepFocus=$isDeep',
        );
        expect(
          fieldRect.center.dx,
          moreOrLessEquals(640, epsilon: 0.5),
          reason: 'isDeepFocus=$isDeep',
        );

        await tester.tapAt(const Offset(40, 300));
        await tester.pump();
        expect(focusNode.hasFocus, isTrue, reason: 'isDeepFocus=$isDeep');
      }
    },
  );

  testWidgets(
    'save failure dialog explains stay, discard and retry with danger discard',
    (tester) async {
      final storage = _FailingDraftStorage();
      final registry = _newRegistry(draftStorage: storage);
      final seeded = await _seedTwoScenes(registry);
      await _pumpShell(tester, registry);

      storage.failWrites = true;
      final field = find.byKey(WorkbenchShellPage.editorTextFieldKey);
      await tester.enterText(field, '保留这一行');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      await _shortcut(tester, LogicalKeyboardKey.arrowUp, alt: true);
      expect(find.text('正文保存失败'), findsOneWidget);
      expect(find.text('留在本章'), findsOneWidget);
      expect(find.text('不保存，仍然离开'), findsOneWidget);
      expect(find.text('重试保存'), findsOneWidget);
      expect(find.text('取消'), findsNothing);
      expect(find.text('放弃离开'), findsNothing);
      final discard = tester.widget<TextButton>(
        find.widgetWithText(TextButton, '不保存，仍然离开'),
      );
      final palette = desktopPalette(tester.element(find.text('正文保存失败')));
      expect(
        discard.style?.foregroundColor?.resolve(<WidgetState>{}),
        palette.danger,
      );

      await tester.tap(find.text('留在本章'));
      await tester.pumpAndSettle();
      expect(find.text('正文保存失败'), findsNothing);
      expect(seeded.workspace.currentScene.id, seeded.second.id);
      expect(find.byKey(WorkbenchShellPage.editorTextFieldKey), findsOneWidget);
      expect(
        tester
            .widget<TextField>(
              find.byKey(WorkbenchShellPage.editorTextFieldKey),
            )
            .controller
            ?.text,
        '保留这一行',
      );

      await _shortcut(tester, LogicalKeyboardKey.arrowUp, alt: true);
      expect(find.text('正文保存失败'), findsOneWidget);
      await tester.tap(find.text('不保存，仍然离开'));
      await tester.pumpAndSettle();
      expect(seeded.workspace.currentScene.id, seeded.first.id);
    },
  );

  testWidgets('save failure retry persists the draft and navigates', (
    tester,
  ) async {
    final storage = _FailingDraftStorage();
    final registry = _newRegistry(draftStorage: storage);
    final seeded = await _seedTwoScenes(registry);
    await _pumpShell(tester, registry);

    storage.failWrites = true;
    await tester.enterText(
      find.byKey(WorkbenchShellPage.editorTextFieldKey),
      '重试后保存',
    );
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    await _shortcut(tester, LogicalKeyboardKey.arrowUp, alt: true);
    expect(find.text('正文保存失败'), findsOneWidget);

    storage.failWrites = false;
    await tester.tap(find.text('重试保存'));
    await tester.pumpAndSettle();
    expect(seeded.workspace.currentScene.id, seeded.first.id);
    expect(
      await seeded.draftStore.readTextForScope(
        '${seeded.workspace.currentProjectId}::${seeded.second.id}',
      ),
      '重试后保存',
    );
  });

  testWidgets(
    'story context error shows retry instead of empty content and recovers',
    (tester) async {
      final registry = _newRegistry();
      final seeded = await _seedTwoScenes(registry);
      final service = _ControllableStoryContextService()..fail = true;
      await _pumpShell(tester, registry, storyContextService: service);

      await tester.tap(find.byTooltip('故事上下文'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('story-context-error')), findsOneWidget);
      expect(find.text('故事上下文读取失败'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('story-context-error')),
          matching: find.textContaining('测试上下文读取失败'),
        ),
        findsOneWidget,
      );
      expect(find.text('本场暂无故事上下文'), findsNothing);
      expect(find.byKey(const ValueKey('story-context-retry')), findsOneWidget);

      final attemptsBefore = service.attempts;
      service.fail = false;
      await tester.tap(find.byKey(const ValueKey('story-context-retry')));
      await tester.pumpAndSettle();
      expect(service.attempts, greaterThan(attemptsBefore));
      expect(find.byKey(const ValueKey('story-context-error')), findsNothing);
      expect(find.text('本场暂无前情记忆'), findsOneWidget);
      expect(seeded.workspace.currentScene.id, seeded.second.id);
    },
  );

  testWidgets(
    'story context retry reloads previous scene tail after read failure',
    (tester) async {
      final storage = _FlakyTailDraftStorage();
      final registry = _newRegistry(draftStorage: storage);
      final seeded = await _seedTwoScenes(
        registry,
        firstText: '第一场结尾正文',
        secondText: '第二场正文',
      );
      final firstScopeId =
          '${seeded.workspace.currentProjectId}::${seeded.first.id}';
      storage
        ..failingScope = firstScopeId
        ..failing = true;
      final service = _ControllableStoryContextService();
      await _pumpShell(tester, registry, storyContextService: service);

      await tester.tap(find.byTooltip('故事上下文'));
      await tester.pumpAndSettle();
      expect(find.textContaining('上一场结尾读取失败'), findsOneWidget);
      expect(find.textContaining('测试上一场读取失败'), findsOneWidget);
      expect(find.text('本场暂无故事上下文'), findsNothing);
      expect(find.text('接续上文'), findsNothing);
      expect(
        find.byKey(const ValueKey('story-context-previous-tail-retry')),
        findsOneWidget,
      );

      final attemptsBefore = service.attempts;
      storage.failing = false;
      await tester.tap(
        find.byKey(const ValueKey('story-context-previous-tail-retry')),
      );
      await tester.pumpAndSettle();
      expect(service.attempts, greaterThan(attemptsBefore));
      expect(find.textContaining('上一场结尾读取失败'), findsNothing);
      expect(find.text('接续上文'), findsOneWidget);
      await tester.tap(find.text('接续上文'));
      await tester.pumpAndSettle();
      expect(find.text('第一场结尾正文'), findsOneWidget);
    },
  );

  testWidgets(
    'story context previous tail retry shows loading instead of stale error',
    (tester) async {
      final storage = _FlakyTailDraftStorage();
      final registry = _newRegistry(draftStorage: storage);
      final seeded = await _seedTwoScenes(
        registry,
        firstText: '第一场结尾正文',
        secondText: '第二场正文',
      );
      final firstScopeId =
          '${seeded.workspace.currentProjectId}::${seeded.first.id}';
      storage
        ..failingScope = firstScopeId
        ..failing = true;
      await _pumpShell(
        tester,
        registry,
        storyContextService: _ControllableStoryContextService(),
      );

      await tester.tap(find.byTooltip('故事上下文'));
      await tester.pumpAndSettle();
      expect(find.textContaining('上一场结尾读取失败'), findsOneWidget);
      final retryButton = find.byKey(
        const ValueKey('story-context-previous-tail-retry'),
      );
      expect(retryButton, findsOneWidget);

      final gate = Completer<void>();
      storage
        ..failing = false
        ..gateScope = firstScopeId
        ..nextLoadGate = gate;
      await tester.tap(retryButton);
      await tester.pump();
      expect(find.textContaining('上一场结尾读取失败'), findsNothing);
      expect(retryButton, findsNothing);
      expect(find.text('正在读取上一场结尾…'), findsOneWidget);
      expect(find.text('接续上文'), findsNothing);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('正在读取上一场结尾…'), findsNothing);
      expect(find.textContaining('上一场结尾读取失败'), findsNothing);
      expect(find.text('接续上文'), findsOneWidget);
      await tester.tap(find.text('接续上文'));
      await tester.pumpAndSettle();
      expect(find.text('第一场结尾正文'), findsOneWidget);
    },
  );

  testWidgets('story context drawer distinguishes loading, error and empty', (
    tester,
  ) async {
    var retries = 0;
    await tester.pumpWidget(
      _drawerHost(
        WorkbenchStoryContextDrawer(
          contextData: null,
          isLoading: true,
          onRetry: () => retries++,
          onClose: () {},
        ),
      ),
    );
    expect(find.text('正在读取故事上下文…'), findsOneWidget);
    expect(find.text('本场暂无故事上下文'), findsNothing);

    await tester.pumpWidget(
      _drawerHost(
        WorkbenchStoryContextDrawer(
          contextData: null,
          loadError: '磁盘读取失败',
          onRetry: () => retries++,
          onClose: () {},
        ),
      ),
    );
    expect(find.byKey(const ValueKey('story-context-error')), findsOneWidget);
    expect(find.textContaining('磁盘读取失败'), findsOneWidget);
    expect(find.text('本场暂无故事上下文'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('story-context-retry')));
    await tester.pump();
    expect(retries, 1);

    await tester.pumpWidget(
      _drawerHost(
        WorkbenchStoryContextDrawer(contextData: null, onClose: () {}),
      ),
    );
    expect(find.text('本场暂无故事上下文'), findsOneWidget);

    await tester.pumpWidget(
      _drawerHost(
        WorkbenchStoryContextDrawer(
          contextData: _story,
          previousSceneTailLoading: true,
          onClose: () {},
        ),
      ),
    );
    expect(find.text('正在读取上一场结尾…'), findsOneWidget);

    await tester.pumpWidget(
      _drawerHost(
        WorkbenchStoryContextDrawer(
          contextData: _story,
          previousSceneTailError: '尾部读取失败',
          onRetry: () => retries++,
          onClose: () {},
        ),
      ),
    );
    expect(find.textContaining('上一场结尾读取失败'), findsOneWidget);
    expect(find.textContaining('尾部读取失败'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('story-context-previous-tail-retry')),
    );
    await tester.pump();
    expect(retries, 2);
  });

  testWidgets('story context entity row toggles from the full row and arrow', (
    tester,
  ) async {
    await tester.pumpWidget(
      _drawerHost(
        WorkbenchStoryContextDrawer(
          contextData: _story,
          onClose: () {},
          onOpenCharacters: () {},
        ),
      ),
    );
    await tester.tap(find.text('人物与设定'));
    await tester.pumpAndSettle();
    expect(find.text('林舟'), findsOneWidget);
    expect(find.text('此时持有'), findsNothing);

    await tester.tap(find.text('林舟'));
    await tester.pumpAndSettle();
    expect(find.text('此时持有'), findsOneWidget);

    await tester.tap(find.text('林舟'));
    await tester.pumpAndSettle();
    expect(find.text('此时持有'), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey('story-context-entity-toggle-lin')),
    );
    await tester.pumpAndSettle();
    expect(find.text('此时持有'), findsOneWidget);
  });

  testWidgets('connected AI panel sends all starter prompts directly', (
    tester,
  ) async {
    final promptController = TextEditingController();
    final promptFocusNode = FocusNode();
    addTearDown(promptController.dispose);
    addTearDown(promptFocusNode.dispose);

    for (final prompt in const ['核对本场人物设定', '分析这段节奏与逻辑', '联网查证背景资料']) {
      final calls = <(String?, bool)>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 360,
                height: 700,
                child: _aiPanel(
                  key: UniqueKey(),
                  canGenerateAi: true,
                  promptController: promptController,
                  promptFocusNode: promptFocusNode,
                  onSendChatMessage: (value, {enableWebSearch = false}) {
                    calls.add((value, enableWebSearch));
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('风格学习'), findsOneWidget);
      expect(find.text(prompt), findsOneWidget);

      await tester.tap(find.text(prompt));
      await tester.pumpAndSettle();
      expect(calls, [(prompt, prompt == '联网查证背景资料')]);
      expect(promptController.text, isEmpty);
      final chip = tester.widget<FilterChip>(
        find.widgetWithText(FilterChip, '联网'),
      );
      expect(chip.selected, prompt == '联网查证背景资料');
    }
  });

  testWidgets('disconnected AI panel hides summary and disables sending', (
    tester,
  ) async {
    final promptController = TextEditingController();
    final promptFocusNode = FocusNode();
    addTearDown(promptController.dispose);
    addTearDown(promptFocusNode.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 360,
              height: 700,
              child: _aiPanel(
                canGenerateAi: false,
                promptController: promptController,
                promptFocusNode: promptFocusNode,
                learnedRules: const ['作者偏好'],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('未连接 AI'), findsOneWidget);
    expect(find.textContaining('本地模型'), findsNothing);
    expect(find.textContaining('风格学习'), findsNothing);
    expect(find.textContaining('已学'), findsNothing);
    expect(find.byKey(WorkbenchShellPage.aiPromptFieldKey), findsNothing);
    expect(find.byKey(WorkbenchShellPage.aiGenerateButtonKey), findsNothing);
  });

  testWidgets('AI starter prompts and send disable without send callback', (
    tester,
  ) async {
    final promptController = TextEditingController(text: '检查这段');
    final promptFocusNode = FocusNode();
    addTearDown(promptController.dispose);
    addTearDown(promptFocusNode.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 360,
              height: 700,
              child: _aiPanel(
                canGenerateAi: true,
                promptController: promptController,
                promptFocusNode: promptFocusNode,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final sendButton = tester.widget<FilledButton>(
      find.byKey(WorkbenchShellPage.aiGenerateButtonKey),
    );
    expect(sendButton.onPressed, isNull);
    final starter = tester.widget<ActionChip>(
      find.widgetWithText(ActionChip, '核对本场人物设定'),
    );
    expect(starter.onPressed, isNull);
  });

  testWidgets('clear chat stays available when conversation exists', (
    tester,
  ) async {
    final promptController = TextEditingController();
    final promptFocusNode = FocusNode();
    addTearDown(promptController.dispose);
    addTearDown(promptFocusNode.dispose);
    var cleared = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 360,
              height: 700,
              child: _aiPanel(
                canGenerateAi: true,
                promptController: promptController,
                promptFocusNode: promptFocusNode,
                chatMessages: const [
                  EditorialChatMessage(isUser: true, text: '这段怎么写？'),
                ],
                onClearChat: () => cleared++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('清空对话'), findsOneWidget);
    await tester.tap(find.text('清空对话'));
    await tester.pump();
    expect(cleared, 1);
  });

  testWidgets('revision badge lights only for unhandled or failed/stale work', (
    tester,
  ) async {
    final registry = _newRegistry();
    final seeded = await _seedTwoScenes(registry);
    await _pumpShell(tester, registry);
    final dot = find.byKey(const ValueKey('workbench-rail-revision-dot'));
    final reportStore = registry.resolve<ChapterQualityReportStore>();
    final quickMarks = registry.resolve<QuickMarkStore>();
    final scopeId = seeded.workspace.currentSceneScopeId;
    ChapterQualityReportRecord report({
      required String id,
      required QualityReportStatus status,
      required int evaluatedAtMs,
      String contentHash = 'hash',
    }) => ChapterQualityReportRecord(
      id: id,
      projectId: seeded.workspace.currentProjectId,
      sceneScopeId: scopeId,
      chapterKey: '第 2 章',
      contentHash: contentHash,
      evaluatorVersion: 'v1',
      status: status,
      evaluatedAtMs: evaluatedAtMs,
    );

    expect(dot, findsNothing);
    expect(
      reportStore.upsertReport(
        report(
          id: 'ready-1',
          status: QualityReportStatus.ready,
          evaluatedAtMs: 100,
        ),
      ),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(dot, findsNothing);

    expect(
      reportStore.upsertReport(
        report(
          id: 'failed-1',
          status: QualityReportStatus.failed,
          evaluatedAtMs: 200,
        ),
      ),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(dot, findsOneWidget);

    expect(
      reportStore.upsertReport(
        report(
          id: 'ready-2',
          status: QualityReportStatus.ready,
          evaluatedAtMs: 300,
        ),
      ),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(dot, findsNothing);

    expect(
      reportStore.upsertReport(
        report(
          id: 'ready-stale',
          status: QualityReportStatus.ready,
          evaluatedAtMs: 400,
          contentHash: 'old-hash',
        ),
      ),
      isTrue,
    );
    reportStore.markStaleIfContentChanged('new-hash', sceneScopeId: scopeId);
    await tester.pumpAndSettle();
    expect(dot, findsOneWidget);

    expect(
      reportStore.upsertReport(
        report(
          id: 'ready-3',
          status: QualityReportStatus.ready,
          evaluatedAtMs: 500,
          contentHash: 'new-hash',
        ),
      ),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(dot, findsNothing);

    final annotation = await quickMarks.addAnnotation(
      category: QuickMarkCategory.custom,
      documentText: '第二章正文',
      startOffset: 0,
      endOffset: 2,
      note: '待改',
    );
    await tester.pumpAndSettle();
    expect(dot, findsOneWidget);

    await quickMarks.updateAnnotation(
      id: annotation.id,
      status: QuickMarkStatus.resolved,
    );
    await tester.pumpAndSettle();
    expect(dot, findsNothing);
  });

  testWidgets(
    'workbench rail exposes core entries and folds the rest into More',
    (tester) async {
      final registry = _newRegistry();
      await _seedTwoScenes(registry);
      await _pumpShell(tester, registry);

      expect(find.byTooltip('AI 对话'), findsOneWidget);
      expect(find.byTooltip('批改'), findsOneWidget);
      expect(find.byTooltip('故事上下文'), findsOneWidget);
      expect(find.text('对话'), findsOneWidget);
      expect(find.text('上下文'), findsOneWidget);
      expect(find.text('更多'), findsOneWidget);
      expect(find.text('设定'), findsNothing);
      final contextLabel = tester.widget<Text>(find.text('上下文'));
      expect(contextLabel.style?.fontSize, greaterThanOrEqualTo(11.5));
      expect(find.byTooltip('版本快照'), findsNothing);
      expect(find.byTooltip('对白模式'), findsNothing);
      expect(find.byTooltip('快速检查'), findsNothing);

      await tester.tap(find.byKey(WorkbenchShellPage.chapterListToggleKey));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(OutlinedButton, '多章批量生成'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭章节抽屉'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('更多工具'));
      await tester.pumpAndSettle();
      expect(find.text('对白'), findsOneWidget);
      expect(find.text('分场'), findsOneWidget);
      expect(find.text('版本快照'), findsOneWidget);
      expect(find.text('快速检查'), findsOneWidget);
      expect(find.text('设置'), findsOneWidget);
      expect(
        find.byKey(WorkbenchShellPage.openVersionsButtonKey),
        findsOneWidget,
      );
      await tester.tap(find.byKey(WorkbenchShellPage.openVersionsButtonKey));
      await tester.pumpAndSettle();
      expect(find.byType(WorkbenchSnapshotDrawer), findsOneWidget);
    },
  );
}

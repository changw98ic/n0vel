import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/story_generation_run_store.dart';
import 'package:novel_writer/app/state/story_generation_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/settings/presentation/settings_shell_page.dart';
import 'package:novel_writer/features/story_generation/plugin/multi_agent_story_studio_plugin.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_candidate_panel.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_command_palette.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_shell_page.dart';

import 'test_support/test_registry.dart';

const _pluginId = MultiAgentStoryStudioPlugin.pluginId;

void main() {
  test('legacy settings use the default workbench preferences', () {
    final settings = AppSettingsSnapshot.fromJson({'model': 'gpt-4.1-mini'});

    expect(settings.editorFontSize, 18.0);
    expect(settings.editorLineHeight, 1.75);
    expect(settings.editorMaxWidth, 740.0);
    expect(settings.defaultFocusTier, 'standard');
    expect(settings.enabledPluginIds, isEmpty);
  });

  test('workbench preferences survive copyWith and a JSON round trip', () {
    final updated = AppSettingsSnapshot.fromJson({}).copyWith(
      editorFontSize: 23,
      editorLineHeight: 1.9,
      editorMaxWidth: 800,
      defaultFocusTier: 'deep',
      enabledPluginIds: {_pluginId, 'another_plugin'},
    );
    final json =
        jsonDecode(jsonEncode(updated.toJson())) as Map<String, Object?>;
    final restored = AppSettingsSnapshot.fromJson(json);

    expect(restored.toJson(), updated.toJson());
    expect(restored, updated);
    expect(restored.hashCode, updated.hashCode);
    expect(restored.copyWith(defaultFocusTier: 'standard'), isNot(updated));
    expect(restored.editorFontSize, 23.0);
    expect(restored.editorLineHeight, 1.9);
    expect(restored.editorMaxWidth, 800.0);
    expect(restored.defaultFocusTier, 'deep');
    expect(restored.enabledPluginIds, {_pluginId, 'another_plugin'});
  });

  test(
    'typography writes preserve valid boundaries and clamp outside them',
    () async {
      final storage = InMemoryAppSettingsStorage();
      final store = AppSettingsStore(storage: storage);
      addTearDown(store.dispose);

      await store.updateEditorTypography(
        fontSize: 28,
        lineHeight: 2.4,
        maxWidth: 960,
      );
      await store.setDefaultFocusTier('deep');
      final saved = AppSettingsSnapshot.fromJson((await storage.load())!);
      expect(saved.editorFontSize, 28.0);
      expect(saved.editorLineHeight, 2.4);
      expect(saved.editorMaxWidth, 960.0);
      expect(saved.defaultFocusTier, 'deep');

      await store.updateEditorTypography(
        fontSize: 1,
        lineHeight: 0,
        maxWidth: 1000,
      );
      expect(store.snapshot.editorFontSize, 14.0);
      expect(store.snapshot.editorLineHeight, 1.4);
      expect(store.snapshot.editorMaxWidth, 960.0);
      expect(store.snapshot.defaultFocusTier, 'deep');

      final invalid = AppSettingsSnapshot.fromJson({
        'editorFontSize': 100,
        'editorLineHeight': 'invalid',
        'editorMaxWidth': 0,
        'defaultFocusTier': 'unsupported',
      });
      expect(invalid.editorFontSize, 28.0);
      expect(invalid.editorLineHeight, 1.75);
      expect(invalid.editorMaxWidth, 560.0);
      expect(invalid.defaultFocusTier, 'standard');

      final nonFinite = saved.copyWith(
        editorFontSize: double.nan,
        editorLineHeight: double.infinity,
        editorMaxWidth: double.negativeInfinity,
      );
      expect(nonFinite.editorFontSize, 18.0);
      expect(nonFinite.editorLineHeight, 1.75);
      expect(nonFinite.editorMaxWidth, 740.0);
    },
  );

  testWidgets('failed enable keeps the studio switch off', (tester) async {
    final registry = createTestRegistry();
    final storage = _RejectingPluginSettingsStorage();
    await storage.save({
      'disabledPluginIds': [_pluginId],
    });
    registry.registerFactory<AppSettingsStore>(
      (_) => AppSettingsStore(storage: storage),
    );
    addTearDown(registry.disposeAll);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [serviceRegistryProvider.overrideWithValue(registry)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const SettingsShellPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(SettingsShellPage.tabPluginsKey));
    await tester.pumpAndSettle();

    final toggle = find.byKey(const ValueKey('settings-plugin-$_pluginId'));
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    storage.rejectWrites = true;
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    expect(find.textContaining('无法保存插件设置。'), findsOneWidget);
    expect((await storage.load())!['disabledPluginIds'], [_pluginId]);
  });

  test('a preference change during startup preserves saved settings', () async {
    final storage = InMemoryAppSettingsStorage();
    await storage.save({'model': 'saved-model', 'editorFontSize': 26});
    final store = AppSettingsStore(storage: storage);
    addTearDown(store.dispose);

    await store.setDefaultFocusTier('deep');

    final saved = AppSettingsSnapshot.fromJson((await storage.load())!);
    expect(saved.model, 'saved-model');
    expect(saved.editorFontSize, 26.0);
    expect(saved.defaultFocusTier, 'deep');
  });

  testWidgets('the default-off studio never loads its run store', (
    tester,
  ) async {
    final registry = createTestRegistry();
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '试写工作室默认关闭');
    // The disabled plugin must not resolve the run store.
    registry.registerFactory<StoryGenerationRunStore>(
      (_) => throw StateError('The disabled plugin resolved its run store.'),
    );
    addTearDown(registry.disposeAll);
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
    await _openStudioCommands(tester);

    expect(find.byKey(WorkbenchShellPage.runRecoveryPromptKey), findsNothing);
    expect(find.text('打开沙盒监控'), findsNothing);
    expect(find.text('在右侧打开 AI 试写'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'restores the studio and removes its workbench entries on disable',
    (tester) async {
      final registry = createTestRegistry();
      final storage = InMemoryAppSettingsStorage();
      await storage.save({
        'enabledPluginIds': [_pluginId],
      });
      registry.registerFactory<AppSettingsStore>(
        (_) => AppSettingsStore(storage: storage),
      );
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '插件恢复测试');
      final runStore = registry.resolve<StoryGenerationRunStore>();
      await runStore.importProjectJson({
        'projectId': workspace.currentProjectId,
        'sceneRunsByScope': {
          workspace.currentSceneScopeId: StoryGenerationRunSnapshot(
            status: StoryGenerationRunStatus.running,
            sceneId: workspace.currentScene.id,
            sceneLabel: '第 1 章',
            headline: 'AI 正在试写',
            summary: '试写被中断',
            stageSummary: '正在准备候选稿',
          ).toJson(),
        },
      });
      await runStore.waitUntilReady();

      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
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
      final settings = registry.resolve<AppSettingsStore>();
      final recoveryBanner = find.byKey(
        WorkbenchShellPage.runRecoveryPromptKey,
      );
      final recoveryDiscard = find.byKey(
        WorkbenchShellPage.runRecoveryDiscardButtonKey,
      );
      expect(recoveryBanner, findsOneWidget);
      expect(
        find.byKey(WorkbenchShellPage.runRecoveryRetryButtonKey),
        findsOneWidget,
      );
      expect(recoveryDiscard, findsOneWidget);
      expect(find.text('检测到未完成的 AI 试写'), findsOneWidget);

      await _openStudioCommands(tester);
      expect(find.text('打开沙盒监控'), findsNothing);
      expect(find.text('在右侧打开 AI 试写'), findsOneWidget);
      await tester.tap(find.text('在右侧打开 AI 试写'));
      await tester.pumpAndSettle();
      expect(find.text('启动 AI 试写'), findsOneWidget);

      final disable = await settings.setPluginEnabled(_pluginId, false);
      expect(disable.succeededWithoutWarnings, isTrue);
      await tester.pumpAndSettle();
      expect((await storage.load())!['enabledPluginIds'], isEmpty);
      expect((await storage.load())!['disabledPluginIds'], [_pluginId]);
      expect(recoveryBanner, findsNothing);
      expect(find.text('启动 AI 试写'), findsNothing);
      expect(find.text('AI 试写'), findsNothing);

      final enable = await settings.setPluginEnabled(_pluginId, true);
      expect(enable.succeededWithoutWarnings, isTrue);
      await tester.pumpAndSettle();
      expect((await storage.load())!['enabledPluginIds'], [_pluginId]);
      expect(find.text('AI 试写'), findsNothing);
      await tester.tap(recoveryDiscard);
      await tester.pumpAndSettle();
      expect(recoveryBanner, findsNothing);
      expect(runStore.snapshot.phase, StoryGenerationRunPhase.cancel);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('settings controls update typography, focus, and plugin state', (
    tester,
  ) async {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final settings = registry.resolve<AppSettingsStore>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [serviceRegistryProvider.overrideWithValue(registry)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const SettingsShellPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(SettingsShellPage.tabAppearanceKey));
    await tester.pumpAndSettle();

    final fontSizeSlider = find.byType(Slider).first;
    await tester.ensureVisible(fontSizeSlider);
    await tester.pumpAndSettle();
    await tester.tap(fontSizeSlider);
    await tester.pumpAndSettle();
    expect(settings.snapshot.editorFontSize, 21.0);

    final deepFocus = find.text('极致专注');
    await tester.ensureVisible(deepFocus);
    await tester.pumpAndSettle();
    await tester.tap(deepFocus);
    await tester.pumpAndSettle();
    expect(settings.snapshot.defaultFocusTier, 'deep');

    await tester.tap(find.byKey(SettingsShellPage.tabPluginsKey));
    await tester.pumpAndSettle();

    final pluginToggle = find.byKey(
      const ValueKey('settings-plugin-$_pluginId'),
    );
    await tester.ensureVisible(pluginToggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(pluginToggle).value, isFalse);
    await tester.tap(pluginToggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(pluginToggle).value, isTrue);
    expect(settings.snapshot.enabledPluginIds.contains(_pluginId), isTrue);
  });

  testWidgets(
    'cancel failure clears when the active run finishes without retrying',
    (tester) async {
      final store = await _pumpControlledStudio(tester);
      store.runGate = Completer<void>();

      await tester.tap(find.byKey(MultiAgentStoryStudioPlugin.startButtonKey));
      await tester.pump();
      expect(store.runCalls, 1);
      expect(
        find.byKey(MultiAgentStoryStudioPlugin.runningIndicatorKey),
        findsOneWidget,
      );

      store.cancelError = '取消失败';
      await tester.tap(find.byKey(MultiAgentStoryStudioPlugin.cancelButtonKey));
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isA<StateError>());
      expect(store.cancelCalls, 1);
      expect(find.text('无法取消试写：取消失败'), findsOneWidget);
      expect(
        find.byKey(MultiAgentStoryStudioPlugin.retryButtonKey),
        findsOneWidget,
      );

      store.runGate!.complete();
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('无法取消试写：取消失败'), findsNothing);
      expect(
        find.byKey(MultiAgentStoryStudioPlugin.retryButtonKey),
        findsNothing,
      );
      expect(
        find.byKey(MultiAgentStoryStudioPlugin.runningIndicatorKey),
        findsNothing,
      );
      expect(
        find.byKey(MultiAgentStoryStudioPlugin.startButtonKey),
        findsOneWidget,
      );
      expect(store.cancelCalls, 1);
    },
  );

  testWidgets(
    'cancel failure retry calls cancel again instead of starting a run',
    (tester) async {
      final store = await _pumpControlledStudio(tester);
      store.runGate = Completer<void>();

      await tester.tap(find.byKey(MultiAgentStoryStudioPlugin.startButtonKey));
      await tester.pump();
      store.cancelError = '取消失败';
      await tester.tap(find.byKey(MultiAgentStoryStudioPlugin.cancelButtonKey));
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isA<StateError>());
      final retry = find.byKey(MultiAgentStoryStudioPlugin.retryButtonKey);
      expect(retry, findsOneWidget);

      store.cancelError = null;
      await tester.tap(retry);
      await tester.pump();
      await tester.pump();
      expect(store.cancelCalls, 2);
      expect(store.runCalls, 1);
      expect(find.text('无法取消试写：取消失败'), findsNothing);
      expect(
        find.byKey(MultiAgentStoryStudioPlugin.retryButtonKey),
        findsNothing,
      );
      expect(
        find.byKey(MultiAgentStoryStudioPlugin.runningIndicatorKey),
        findsNothing,
      );

      store.runGate!.complete();
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('无法取消试写：取消失败'), findsNothing);
      expect(store.runCalls, 1);
    },
  );

  testWidgets('start retry reruns the start and hides while batch blocks it', (
    tester,
  ) async {
    final store = await _pumpControlledStudio(tester);
    store.runError = '服务不可用';

    await tester.tap(find.byKey(MultiAgentStoryStudioPlugin.startButtonKey));
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isA<StateError>());
    expect(store.runCalls, 1);
    expect(find.text('无法启动试写：服务不可用'), findsOneWidget);
    final retry = find.byKey(MultiAgentStoryStudioPlugin.retryButtonKey);
    expect(retry, findsOneWidget);

    store.batchRunning = true;
    store.emit();
    await tester.pump();
    expect(find.text('无法启动试写：服务不可用'), findsOneWidget);
    expect(retry, findsNothing);

    store.batchRunning = false;
    store.emit();
    await tester.pump();
    expect(retry, findsOneWidget);

    store.runError = null;
    await tester.tap(retry);
    await tester.pump();
    await tester.pump();
    expect(store.runCalls, 2);
    expect(find.textContaining('无法启动试写'), findsNothing);
    expect(
      find.byKey(MultiAgentStoryStudioPlugin.retryButtonKey),
      findsNothing,
    );
  });

  testWidgets('edited candidate retry keeps edited prose and its error label', (
    tester,
  ) async {
    final store = await _pumpControlledStudio(tester, readyCandidate: true);
    store.runError = '复审失败';

    await tester.tap(find.byKey(WorkbenchCandidatePanel.editButtonKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '作者改稿后的正文。');
    await tester.pump();
    await tester.tap(find.text('提交复审'));
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isA<StateError>());
    expect(store.editedProseCalls, ['作者改稿后的正文。']);
    expect(find.text('无法提交候选稿复审：复审失败'), findsOneWidget);
    final retry = find.byKey(MultiAgentStoryStudioPlugin.retryButtonKey);
    expect(retry, findsOneWidget);

    await tester.tap(retry);
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isA<StateError>());
    expect(store.editedProseCalls, ['作者改稿后的正文。', '作者改稿后的正文。']);
    expect(find.text('无法提交候选稿复审：复审失败'), findsOneWidget);
    expect(find.textContaining('无法启动试写'), findsNothing);
  });
}

Future<void> _openStudioCommands(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
  final palette = find.byType(WorkbenchCommandPalette);
  expect(palette, findsOneWidget);
  await tester.enterText(
    find.descendant(of: palette, matching: find.byType(TextField)),
    '插件',
  );
  await tester.pumpAndSettle();
}

class _RejectingPluginSettingsStorage extends InMemoryAppSettingsStorage {
  bool rejectWrites = false;

  @override
  Future<AppSettingsSaveResult> save(Map<String, Object?> data) async {
    if (rejectWrites) {
      return const AppSettingsSaveResult(
        issue: AppSettingsPersistenceIssue.fileWriteFailed,
      );
    }
    return super.save(data);
  }
}

Future<_ControlledStudioRunStore> _pumpControlledStudio(
  WidgetTester tester, {
  bool readyCandidate = false,
}) async {
  final registry = createTestRegistry();
  final storage = InMemoryAppSettingsStorage();
  await storage.save({
    'providerName': '测试服务',
    'baseUrl': 'https://api.example.test/v1',
    'model': 'gpt-4.1-mini',
    'apiKey': 'test-key',
    'connectTimeoutMs': 30000,
    'sendTimeoutMs': 30000,
    'receiveTimeoutMs': 30000,
    'idleTimeoutMs': 30000,
    'maxConcurrentRequests': 1,
    'themePreference': 'light',
    'enabledPluginIds': [_pluginId],
  });
  registry.registerFactory<AppSettingsStore>(
    (_) => AppSettingsStore(storage: storage),
  );
  addTearDown(registry.disposeAll);
  final workspace = registry.resolve<AppWorkspaceStore>();
  workspace.createProject(projectName: '试写工作室重试测试');
  final scene = workspace.currentScene;
  final settings = registry.resolve<AppSettingsStore>();
  final generation = registry.resolve<StoryGenerationStore>();
  final initialSnapshot = readyCandidate
      ? _readyStudioSnapshot(scene.id)
      : StoryGenerationRunSnapshot(
          status: StoryGenerationRunStatus.idle,
          sceneId: scene.id,
          sceneLabel: '第 1 章',
          headline: '等待试写',
          summary: '',
          stageSummary: '',
        );
  final store = _ControlledStudioRunStore(
    settingsStore: settings,
    workspaceStore: workspace,
    generationStore: generation,
    initialSnapshot: initialSnapshot,
    sceneScopeId: workspace.currentSceneScopeId,
  );
  registry.registerFactory<StoryGenerationRunStore>((_) => store);
  tester.view.physicalSize = const Size(1280, 820);
  tester.view.devicePixelRatio = 1.0;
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
  expect(settings.isReady, isTrue);
  expect(settings.hasAnyReadyConfiguration, isTrue);
  await _openStudioCommands(tester);
  await tester.tap(find.text('在右侧打开 AI 试写'));
  await tester.pumpAndSettle();
  expect(find.byKey(MultiAgentStoryStudioPlugin.panelBodyKey), findsOneWidget);
  return store;
}

StoryGenerationRunSnapshot _readyStudioSnapshot(String sceneId) {
  return StoryGenerationRunSnapshot.fromJson({
    'status': StoryGenerationRunStatus.completed.name,
    'phase': StoryGenerationRunPhase.feedback.name,
    'sceneId': sceneId,
    'sceneLabel': '第 1 章',
    'headline': 'AI 试写完成',
    'summary': '候选稿等待作者采纳。',
    'stageSummary': '候选稿已生成',
    'runId': 'run-1',
    'candidateProse': '原始候选正文。',
    'candidateRevision': 0,
    'candidateHash': 'candidate-hash',
    'candidateFinalProseHash': 'final-prose-hash',
    'candidateDeterministicGateEvidenceHash': 'gate-hash',
    'candidateFinalCouncilEvidenceHash': 'council-hash',
    'candidateQualityEvidenceHash': 'quality-hash',
    'candidatePendingWriteSetHash': 'writes-hash',
    'candidateMaterialDigest': 'materials-hash',
    'candidateInputDigest': 'input-hash',
    'candidateBaseDraftHash': 'draft-hash',
    'candidateGenerationBundleHash': 'bundle-hash',
  });
}

class _ControlledStudioRunStore extends StoryGenerationRunStore {
  _ControlledStudioRunStore({
    required super.settingsStore,
    required super.workspaceStore,
    required super.generationStore,
    required StoryGenerationRunSnapshot initialSnapshot,
    required String sceneScopeId,
  }) : _currentSnapshot = initialSnapshot,
       _scopeId = sceneScopeId;

  final String _scopeId;
  StoryGenerationRunSnapshot _currentSnapshot;
  bool batchRunning = false;
  int runCalls = 0;
  int cancelCalls = 0;
  String? runError;
  String? cancelError;
  Completer<void>? runGate;
  final editedProseCalls = <String>[];

  @override
  StoryGenerationRunSnapshot get snapshot => _currentSnapshot;

  @override
  String get activeSceneScopeId => _scopeId;

  @override
  bool get isBatchRunning => batchRunning;

  void emit() => notifyListeners();

  @override
  Future<void> beginEditedCandidateRevision(String prose) async {
    editedProseCalls.add(prose);
    _currentSnapshot = _currentSnapshot.copyWith(
      status: StoryGenerationRunStatus.running,
      phase: StoryGenerationRunPhase.candidate,
      candidateProse: prose,
      clearCandidateProof: true,
      headline: '作者改稿待复审',
      summary: '等待复审。',
      stageSummary: '等待重新验证',
      errorDetail: '',
    );
    notifyListeners();
  }

  @override
  Future<void> runCurrentScene({
    bool forceFailure = false,
    String? outlineOverride,
    String? rulesOverride,
  }) async {
    runCalls += 1;
    final gate = runGate;
    if (gate != null) {
      _currentSnapshot = StoryGenerationRunSnapshot(
        status: StoryGenerationRunStatus.running,
        phase: StoryGenerationRunPhase.draft,
        sceneId: _currentSnapshot.sceneId,
        sceneLabel: _currentSnapshot.sceneLabel,
        headline: 'AI 正在准备本章',
        summary: '正在准备候选稿。',
        stageSummary: '正在准备候选稿',
        runId: _currentSnapshot.runId.isEmpty
            ? 'run-1'
            : _currentSnapshot.runId,
      );
      notifyListeners();
      await gate.future;
      if (_currentSnapshot.status == StoryGenerationRunStatus.running) {
        _currentSnapshot = _currentSnapshot.copyWith(
          status: StoryGenerationRunStatus.completed,
          phase: StoryGenerationRunPhase.feedback,
          headline: 'AI 试写完成',
          summary: '试写完成。',
          stageSummary: '候选稿已生成',
          errorDetail: '',
        );
        notifyListeners();
      }
      return;
    }
    final error = runError;
    if (error != null) {
      _currentSnapshot = _currentSnapshot.copyWith(
        status: StoryGenerationRunStatus.failed,
        phase: StoryGenerationRunPhase.fail,
        headline: 'AI 试写失败',
        summary: 'AI 写作停止。',
        stageSummary: '失败',
        errorDetail: error,
      );
      notifyListeners();
      throw StateError(error);
    }
    _currentSnapshot = _currentSnapshot.copyWith(
      status: StoryGenerationRunStatus.completed,
      phase: StoryGenerationRunPhase.feedback,
      headline: 'AI 试写完成',
      summary: '试写完成。',
      stageSummary: '候选稿已生成',
      errorDetail: '',
    );
    notifyListeners();
  }

  @override
  Future<bool> cancelCurrentRun() async {
    cancelCalls += 1;
    final error = cancelError;
    if (error != null) {
      throw StateError(error);
    }
    if (_currentSnapshot.status != StoryGenerationRunStatus.running) {
      return false;
    }
    _currentSnapshot = _currentSnapshot.copyWith(
      status: StoryGenerationRunStatus.cancelled,
      phase: StoryGenerationRunPhase.cancel,
      headline: 'AI 试写已取消',
      summary: '试写已取消。',
      stageSummary: '已取消',
    );
    notifyListeners();
    return true;
  }
}

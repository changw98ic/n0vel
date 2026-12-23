import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/events/app_event_bus.dart';
import 'package:novel_writer/app/state/app_draft_storage.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_workspace_storage.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/cached_project_storage.dart';
import 'package:novel_writer/app/state/story_generation_run_storage.dart';
import 'package:novel_writer/app/state/story_generation_run_store.dart';
import 'package:novel_writer/app/state/story_generation_storage.dart';
import 'package:novel_writer/app/state/story_generation_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/desktop_status_modal.dart';
import 'package:novel_writer/app/widgets/desktop_theme.dart';
import 'package:novel_writer/features/story_generation/data/character_memory_delta_models.dart';
import 'package:novel_writer/features/story_generation/data/character_visible_context_models.dart';
import 'package:novel_writer/features/story_generation/data/generation_commit_coordinator.dart';
import 'package:novel_writer/features/story_generation/data/generation_ledger.dart';
import 'package:novel_writer/features/story_generation/data/generation_ledger_candidate_finalizer.dart';
import 'package:novel_writer/features/story_generation/data/pipeline_stage_runner_impl.dart';
import 'package:novel_writer/features/story_generation/data/production_pre_quality_gate.dart';
import 'package:novel_writer/features/story_generation/data/scene_roleplay_session_models.dart';
import 'package:novel_writer/features/story_generation/domain/scene_models.dart';
import 'package:novel_writer/features/story_generation/plugin/multi_agent_story_studio_plugin.dart';
import 'package:novel_writer/features/story_generation/presentation/chapter_batch_dialog.dart';
import 'package:novel_writer/features/workbench/domain/workbench_orchestrator.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_candidate_panel.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  group('WorkbenchCandidatePanel cleanup', () {
    testWidgets(
      'accept busy state disables both actions and keeps reject label',
      (tester) async {
        var acceptCalls = 0;
        var rejectCalls = 0;
        final acceptCompleter = Completer<void>();
        await _pumpCandidatePanel(
          tester,
          snapshot: _readySnapshot(),
          onAccept: () {
            acceptCalls += 1;
            return acceptCompleter.future;
          },
          onReject: () async => rejectCalls += 1,
        );

        await tester.tap(find.byKey(WorkbenchCandidatePanel.acceptButtonKey));
        await tester.pump();

        expect(acceptCalls, 1);
        expect(rejectCalls, 0);
        expect(find.text('正在提交…'), findsOneWidget);
        expect(find.text('拒绝候选稿'), findsOneWidget);
        expect(find.text('正在处理…'), findsNothing);
        expect(find.text('正在拒绝…'), findsNothing);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(WorkbenchCandidatePanel.acceptButtonKey),
              )
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(WorkbenchCandidatePanel.rejectButtonKey),
              )
              .onPressed,
          isNull,
        );

        await tester.tap(find.byKey(WorkbenchCandidatePanel.acceptButtonKey));
        await tester.pump();
        expect(acceptCalls, 1);

        acceptCompleter.complete();
        await tester.pump();
        await tester.pump();
        expect(find.text('采纳候选稿'), findsOneWidget);
        expect(find.text('拒绝候选稿'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(WorkbenchCandidatePanel.acceptButtonKey),
              )
              .onPressed,
          isNotNull,
        );
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(WorkbenchCandidatePanel.rejectButtonKey),
              )
              .onPressed,
          isNotNull,
        );
      },
    );

    testWidgets(
      'reject busy state keeps accept label and disables both actions',
      (tester) async {
        var acceptCalls = 0;
        var rejectCalls = 0;
        final rejectCompleter = Completer<void>();
        await _pumpCandidatePanel(
          tester,
          snapshot: _readySnapshot(),
          onAccept: () async => acceptCalls += 1,
          onReject: () {
            rejectCalls += 1;
            return rejectCompleter.future;
          },
        );

        await tester.tap(find.byKey(WorkbenchCandidatePanel.rejectButtonKey));
        await tester.pump();

        expect(rejectCalls, 1);
        expect(acceptCalls, 0);
        expect(find.text('正在拒绝…'), findsOneWidget);
        expect(find.text('采纳候选稿'), findsOneWidget);
        expect(find.text('正在提交…'), findsNothing);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(WorkbenchCandidatePanel.acceptButtonKey),
              )
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(WorkbenchCandidatePanel.rejectButtonKey),
              )
              .onPressed,
          isNull,
        );

        await tester.tap(find.byKey(WorkbenchCandidatePanel.rejectButtonKey));
        await tester.pump();
        expect(rejectCalls, 1);

        rejectCompleter.complete();
        await tester.pump();
        await tester.pump();
        expect(find.text('采纳候选稿'), findsOneWidget);
        expect(find.text('拒绝候选稿'), findsOneWidget);
      },
    );

    testWidgets(
      'light theme candidate colors come from palette with contrast',
      (tester) async {
        final longProse = List.generate(
          8,
          (index) => '第 ${index + 1} 段候选正文，用来验证长文预览与配色对比度。',
        ).join('\n\n');
        await _pumpCandidatePanel(
          tester,
          snapshot: _readySnapshot(candidateProse: longProse),
          theme: AppTheme.light(),
        );

        final context = tester.element(
          find.byKey(WorkbenchCandidatePanel.panelKey),
        );
        final palette = desktopPalette(context);
        final panel = tester.widget<Container>(
          find.byKey(WorkbenchCandidatePanel.panelKey),
        );
        expect((panel.decoration! as BoxDecoration).color, palette.elevated);

        final preview = tester.widget<Container>(
          find.byKey(WorkbenchCandidatePanel.previewKey),
        );
        final previewColor = (preview.decoration! as BoxDecoration).color!;
        expect(previewColor, palette.subtle);

        final prose = tester.widget<SelectableText>(
          find.byKey(WorkbenchCandidatePanel.proseKey),
        );
        final proseColor = prose.style!.color!;
        expect(proseColor, palette.foregroundPrimary);
        expect(proseColor, isNot(Colors.white));
        expect(_contrastRatio(proseColor, previewColor), greaterThan(4.5));

        final headline = tester.widget<Text>(
          find.byKey(WorkbenchCandidatePanel.statusKey),
        );
        expect(headline.style!.color, palette.foregroundPrimary);
        expect(headline.style!.color, isNot(Colors.white));

        expect(
          find.descendant(
            of: find.byKey(WorkbenchCandidatePanel.previewKey),
            matching: find.byType(Scrollbar),
          ),
          findsOneWidget,
        );
        expect(find.byKey(WorkbenchCandidatePanel.summaryKey), findsOneWidget);
        final summary = tester.widget<Text>(
          find.byKey(WorkbenchCandidatePanel.summaryKey),
        );
        expect(summary.data, contains('字'));
        expect(summary.data, contains('段'));

        await tester.tap(find.byKey(WorkbenchCandidatePanel.expandButtonKey));
        await tester.pumpAndSettle();
        expect(find.byType(DesktopModalDialog), findsOneWidget);
        expect(find.text('候选稿全文'), findsOneWidget);
        final fullProse = tester.widget<SelectableText>(
          find.byKey(WorkbenchCandidatePanel.fullProseKey),
        );
        expect(fullProse.data, longProse);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(DesktopModalDialog), findsNothing);
      },
    );
  });

  group('MultiAgentStoryStudioPlugin cleanup', () {
    testWidgets('candidate keeps accept as the only primary action', (
      tester,
    ) async {
      final harness = await _Harness.create();
      addTearDown(harness.dispose);
      final snapshot = _readySnapshot(
        sceneId: harness.workspace.currentScene.id,
      );
      await harness.runStorage.save({
        ...snapshot.toJson(),
        'sceneScopeId': harness.workspace.currentSceneScopeId,
      }, sceneScopeId: harness.workspace.currentSceneScopeId);
      final store = harness.buildStore(includeLedger: false);
      addTearDown(store.dispose);
      await store.ready;
      expect(store.snapshot.candidatePresentation.canAccept, isTrue);

      final registry = _registryFor(harness, store);
      addTearDown(registry.disposeAll);
      final plugin = MultiAgentStoryStudioPlugin();
      await _pumpPlugin(tester, plugin: plugin, registry: registry);
      await tester.pumpAndSettle();

      expect(MultiAgentStoryStudioPlugin.panelLabel, 'AI 试写');
      expect(find.textContaining('多 Agent 试写'), findsNothing);
      expect(find.textContaining('AI 试写'), findsWidgets);
      expect(find.byKey(WorkbenchCandidatePanel.panelKey), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
      expect(
        tester.widget(find.byKey(WorkbenchCandidatePanel.acceptButtonKey)),
        isA<FilledButton>(),
      );

      final startButton = find.byKey(
        MultiAgentStoryStudioPlugin.startButtonKey,
      );
      expect(startButton, findsOneWidget);
      expect(tester.widget(startButton), isA<OutlinedButton>());
      expect(
        find.descendant(of: startButton, matching: find.text('重新试写')),
        findsOneWidget,
      );

      final editButton = find.byKey(WorkbenchCandidatePanel.editButtonKey);
      expect(editButton, findsOneWidget);
      expect(tester.widget(editButton), isA<TextButton>());
      expect(tester.widget<TextButton>(editButton).onPressed, isNotNull);
      final actionWrap = find.ancestor(
        of: find.byKey(WorkbenchCandidatePanel.acceptButtonKey),
        matching: find.byType(Wrap),
      );
      expect(actionWrap, findsOneWidget);
      expect(
        find.descendant(
          of: actionWrap,
          matching: find.byKey(WorkbenchCandidatePanel.rejectButtonKey),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: actionWrap, matching: editButton),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('running state shows progress indicator and current stage', (
      tester,
    ) async {
      final harness = await _Harness.create();
      addTearDown(harness.dispose);
      final entered = Completer<void>();
      final release = Completer<void>();
      final completed = Completer<void>();
      final store = harness.buildStore(
        runnerFactory: (settings) => _PassingRunner(
          settingsStore: settings,
          prose: _passingProse,
          beforeOutput: (prepared) async {
            if (!entered.isCompleted) entered.complete();
            await release.future;
          },
        ),
      );
      addTearDown(store.dispose);
      await store.ready;
      void onStoreChanged() {
        if (!completed.isCompleted &&
            store.snapshot.status == StoryGenerationRunStatus.completed &&
            store.snapshot.candidateProse.isNotEmpty) {
          completed.complete();
        }
      }

      store.addListener(onStoreChanged);
      addTearDown(() => store.removeListener(onStoreChanged));

      final registry = _registryFor(harness, store);
      addTearDown(registry.disposeAll);
      final plugin = MultiAgentStoryStudioPlugin();
      await _pumpPlugin(tester, plugin: plugin, registry: registry);
      await tester.pump();

      expect(find.text('启动 AI 试写'), findsOneWidget);
      expect(find.textContaining('多 Agent 试写'), findsNothing);
      expect(find.textContaining('AI 试写'), findsWidgets);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(MultiAgentStoryStudioPlugin.startButtonKey),
            )
            .onPressed,
        isNotNull,
      );

      await tester.tap(find.byKey(MultiAgentStoryStudioPlugin.startButtonKey));
      await tester.pump();
      await tester.runAsync(() async {
        await entered.future.timeout(const Duration(seconds: 10));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final runningCard = find.byKey(
        MultiAgentStoryStudioPlugin.runningIndicatorKey,
      );
      expect(runningCard, findsOneWidget);
      expect(
        find.descendant(
          of: runningCard,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: runningCard,
          matching: find.byType(LinearProgressIndicator),
        ),
        findsOneWidget,
      );
      final stage = tester.widget<Text>(
        find.byKey(MultiAgentStoryStudioPlugin.runningStageKey),
      );
      expect(stage.data, contains('当前阶段：'));
      expect(stage.data, contains('正在准备候选稿'));
      expect(
        find.byKey(MultiAgentStoryStudioPlugin.startButtonKey),
        findsNothing,
      );
      final cancel = find.byKey(MultiAgentStoryStudioPlugin.cancelButtonKey);
      expect(cancel, findsOneWidget);
      expect(tester.widget<OutlinedButton>(cancel).onPressed, isNotNull);

      await tester.runAsync(() async {
        release.complete();
        await completed.future;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pumpAndSettle();

      expect(runningCard, findsNothing);
      expect(find.byKey(WorkbenchCandidatePanel.panelKey), findsOneWidget);
      expect(
        find.byKey(WorkbenchCandidatePanel.acceptButtonKey),
        findsOneWidget,
      );
      expect(find.text('采纳候选稿'), findsOneWidget);
      expect(find.text('重新试写'), findsOneWidget);
      expect(find.textContaining('多 Agent 试写'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('ChapterBatchDialog cleanup', () {
    testWidgets('idle dialog uses DesktopModalDialog with labeled selection', (
      tester,
    ) async {
      final harness = await _Harness.create();
      addTearDown(harness.dispose);
      harness.createBatchProject();
      final store = harness.buildStore(includeLedger: false);
      addTearDown(store.dispose);
      await store.ready;

      final registry = _registryFor(harness, store);
      addTearDown(registry.disposeAll);
      await _pumpDialogLauncher(tester, registry: registry);

      await tester.tap(find.text('打开批量生成'));
      await tester.pumpAndSettle();

      expect(find.byType(DesktopModalDialog), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('选择要生成的章节'), findsOneWidget);
      expect(find.text('开始批量生成'), findsOneWidget);
      expect(find.text('关闭'), findsOneWidget);
      expect(find.text('后台运行'), findsNothing);
      expect(find.byKey(ChapterBatchDialogKeys.progressBarKey), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('running dialog shows progress and background-run action', (
      tester,
    ) async {
      final harness = await _Harness.create();
      addTearDown(harness.dispose);
      final scenes = harness.createBatchProject();
      final batchDraft = harness.createBatchDraft();
      final release = Completer<void>();
      final store = harness.buildStore(
        batchDraft: batchDraft,
        runnerFactory: (settings) => _PassingRunner(
          settingsStore: settings,
          prose: _passingProse,
          beforeOutput: (prepared) async {
            await release.future;
          },
        ),
      );
      addTearDown(store.dispose);
      await store.ready;

      final registry = _registryFor(harness, store);
      addTearDown(registry.disposeAll);
      await _pumpDialogLauncher(tester, registry: registry);

      late Future<void> batchFuture;
      await tester.runAsync(() async {
        batchFuture = store.startBatchGeneration([
          for (final scene in scenes) scene.id,
        ]);
        final jobStarted = Completer<void>();
        void onStoreChanged() {
          if (!jobStarted.isCompleted &&
              store.batchJob?.items.isNotEmpty == true &&
              store.batchJob!.items.first.status ==
                  ChapterBatchItemStatus.running) {
            jobStarted.complete();
          }
        }

        store.addListener(onStoreChanged);
        try {
          if (store.batchJob?.items.firstOrNull?.status !=
              ChapterBatchItemStatus.running) {
            await jobStarted.future.timeout(const Duration(seconds: 5));
          }
        } finally {
          store.removeListener(onStoreChanged);
        }
      });
      await tester.pump();

      await tester.tap(find.text('打开批量生成'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(DesktopModalDialog), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      final progressBar = tester.widget<LinearProgressIndicator>(
        find.byKey(ChapterBatchDialogKeys.progressBarKey),
      );
      expect(progressBar.value, 0.0);
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      final activeText = tester
          .widget<Text>(find.byKey(ChapterBatchDialogKeys.activeItemKey))
          .data!;
      expect(activeText, startsWith('正在处理：'));
      expect(find.text('已完成 0 / 3'), findsOneWidget);
      expect(find.text('后台运行'), findsOneWidget);
      expect(find.text('关闭'), findsNothing);
      expect(find.textContaining('任务会继续在后台生成'), findsOneWidget);

      await tester.tap(find.byKey(ChapterBatchDialogKeys.backgroundButtonKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(DesktopModalDialog), findsNothing);
      expect(store.isBatchRunning, isTrue);

      release.complete();
      await _drainBatch(tester, batchFuture);
      expect(store.isBatchRunning, isFalse);
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}

Future<void> _drainBatch(WidgetTester tester, Future<void> batchFuture) async {
  var done = false;
  Object? error;
  StackTrace? stackTrace;
  unawaited(
    batchFuture.then(
      (_) => done = true,
      onError: (Object caught, StackTrace stack) {
        error = caught;
        stackTrace = stack;
        done = true;
      },
    ),
  );
  for (var attempt = 0; attempt < 200 && !done; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  expect(done, isTrue, reason: '批量生成未在预期时间内结束');
  if (error != null) {
    Error.throwWithStackTrace(error!, stackTrace!);
  }
}

Future<void> _pumpCandidatePanel(
  WidgetTester tester, {
  required StoryGenerationRunSnapshot snapshot,
  ThemeData? theme,
  Future<void> Function()? onAccept,
  Future<void> Function()? onReject,
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.light(),
      home: Scaffold(
        body: WorkbenchCandidatePanel(
          presentation: snapshot.candidatePresentation,
          actionFeedback: const WorkbenchCandidateActionFeedback(
            state: WorkbenchCandidateActionState.idle,
          ),
          onAccept: onAccept ?? () async {},
          onReject: onReject ?? () async {},
        ),
      ),
    ),
  );
}

Future<void> _pumpPlugin(
  WidgetTester tester, {
  required MultiAgentStoryStudioPlugin plugin,
  required ServiceRegistry registry,
}) {
  return tester.pumpWidget(
    ProviderScope(
      overrides: [serviceRegistryProvider.overrideWithValue(registry)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => plugin.buildStudioPanel(context, ref),
          ),
        ),
      ),
    ),
  );
}

Future<void> _pumpDialogLauncher(
  WidgetTester tester, {
  required ServiceRegistry registry,
}) {
  return tester.pumpWidget(
    ProviderScope(
      overrides: [serviceRegistryProvider.overrideWithValue(registry)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showChapterBatchDialog(context),
              child: const Text('打开批量生成'),
            ),
          ),
        ),
      ),
    ),
  );
}

ServiceRegistry _registryFor(_Harness harness, StoryGenerationRunStore store) {
  return ServiceRegistry()
    ..registerSingleton(harness.workspace, owned: false)
    ..registerSingleton(harness.settings, owned: false)
    ..registerSingleton(harness.generation, owned: false)
    ..registerSingleton(store, owned: false);
}

double _contrastRatio(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  final lighter = math.max(first, second);
  final darker = math.min(first, second);
  return (lighter + 0.05) / (darker + 0.05);
}

StoryGenerationRunSnapshot _readySnapshot({
  String candidateProse = '这是经过验证的候选正文。',
  String sceneId = 'scene-1',
}) {
  return StoryGenerationRunSnapshot(
    status: StoryGenerationRunStatus.completed,
    phase: StoryGenerationRunPhase.feedback,
    sceneId: sceneId,
    sceneLabel: '第一章 / 场景 1',
    headline: 'AI 试写完成',
    summary: '候选等待作者采纳。',
    stageSummary: '候选稿已生成，等待作者采纳',
    runId: 'run-1',
    candidateProse: candidateProse,
    candidateProof: const DurableCandidateReference(
      runId: 'run-1',
      candidateRevision: 0,
      candidateHash: 'candidate-hash',
      finalProseHash: 'final-prose-hash',
      deterministicGateEvidenceHash: 'gate-hash',
      finalCouncilEvidenceHash: 'council-hash',
      qualityEvidenceHash: 'quality-hash',
      pendingWriteSetHash: 'writes-hash',
      materialDigest: 'materials-hash',
      inputDigest: 'input-hash',
      baseDraftHash: 'draft-hash',
      generationBundleHash:
          'sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    ),
  );
}

class _Harness {
  _Harness._({
    required this.db,
    required this.ledger,
    required this.coordinator,
    required this.settings,
    required this.eventBus,
    required this.workspace,
    required this.generation,
    required this.draft,
    required this.runStorage,
  });

  static Future<_Harness> create() async {
    final db = sqlite3.openInMemory();
    db.execute('PRAGMA foreign_keys = ON');
    final ledger = GenerationLedgerSqliteStore(db: db)..ensureTables();
    final coordinator = GenerationCommitCoordinator(db: db)..ensureTables();
    final settings = AppSettingsStore(storage: InMemoryAppSettingsStorage());
    final eventBus = AppEventBus();
    final workspace = AppWorkspaceStore(
      storage: InMemoryAppWorkspaceStorage(),
      eventBus: eventBus,
    );
    workspace.loadSampleProject();
    final generation = StoryGenerationStore(
      storage: InMemoryStoryGenerationStorage(),
      workspaceStore: workspace,
    );
    await generation.waitUntilReady();
    final draft = AppDraftStore(
      storage: InMemoryAppDraftStorage(),
      workspaceStore: workspace,
    );
    draft.updateText('作者原稿');
    db.execute(
      'INSERT INTO draft_documents (project_id, text_body, updated_at_ms) '
      'VALUES (?, ?, ?)',
      [workspace.currentSceneScopeId, '作者原稿', 1],
    );
    await settings.save(
      providerName: '本地测试服务',
      baseUrl: 'https://api.example.com/v1',
      model: 'test-model',
      apiKey: 'test-key',
      timeoutMs: 1000,
    );
    expect(settings.hasAnyReadyConfiguration, isTrue);
    expect(settings.hasPersistenceIssue, isFalse);
    return _Harness._(
      db: db,
      ledger: ledger,
      coordinator: coordinator,
      settings: settings,
      eventBus: eventBus,
      workspace: workspace,
      generation: generation,
      draft: draft,
      runStorage: InMemoryStoryGenerationRunStorage(),
    );
  }

  final Database db;
  final GenerationLedgerSqliteStore ledger;
  final GenerationCommitCoordinator coordinator;
  final AppSettingsStore settings;
  final AppEventBus eventBus;
  final AppWorkspaceStore workspace;
  final StoryGenerationStore generation;
  final AppDraftStore draft;
  final InMemoryStoryGenerationRunStorage runStorage;

  StoryGenerationRunStore buildStore({
    bool includeLedger = true,
    AppDraftStore? batchDraft,
    PipelineStageRunnerImpl Function(AppSettingsStore settings)? runnerFactory,
  }) {
    return StoryGenerationRunStore(
      settingsStore: settings,
      workspaceStore: workspace,
      generationStore: generation,
      draftStore: batchDraft ?? draft,
      storage: runStorage,
      eventBus: batchDraft == null ? null : eventBus,
      generationLedger: includeLedger ? ledger : null,
      generationCandidateFinalizer: includeLedger
          ? GenerationLedgerCandidateFinalizer(ledger: ledger)
          : null,
      generationCommitCoordinator: batchDraft == null
          ? (includeLedger ? coordinator : null)
          : GenerationCommitCoordinator(db: db, draftStore: batchDraft),
      orchestratorFactory: runnerFactory,
    );
  }

  List<SceneRecord> createBatchProject() {
    workspace.createProject(projectName: '批量测试');
    workspace.createScene('开门', chapterLabel: '第 1 章 / 场景 01');
    workspace.createScene('问路', chapterLabel: '第 2 章 / 场景 01');
    workspace.createScene('到家', chapterLabel: '第 3 章 / 场景 01');
    return workspace.scenes;
  }

  AppDraftStore createBatchDraft() {
    final batchDraft = AppDraftStore(
      storage: _BatchDraftStorage(),
      workspaceStore: workspace,
      eventBus: eventBus,
    );
    addTearDown(batchDraft.dispose);
    return batchDraft;
  }

  void dispose() {
    draft.dispose();
    generation.dispose();
    workspace.dispose();
    eventBus.dispose();
    settings.dispose();
    db.dispose();
  }
}

const _passingProse = '「证据就在这里，追兵已经到了。」他把文件压在桌上，门外的脚步声正在逼近。';

class _PassingRunner extends PipelineStageRunnerImpl {
  _PassingRunner({
    required super.settingsStore,
    required this.prose,
    this.beforeOutput,
  });

  final String prose;
  final Future<void> Function(PreparedSceneBrief)? beforeOutput;

  @override
  Future<SceneRuntimeOutput> runPreparedScene(
    PreparedSceneBrief prepared, {
    ProjectMaterialSnapshot? materials,
    void Function()? onSpeculationReady,
  }) async {
    await beforeOutput?.call(prepared);
    final brief = prepared.brief;
    final preQuality = ProductionPreQualityGate.standard.verifyPipelinePolish(
      brief: brief,
      materials: materials ?? const ProjectMaterialSnapshot(),
      prePolishProse: prose,
      finalProse: prose,
    );
    return SceneRuntimeOutput(
      brief: brief,
      resolvedCast: const [],
      director: const SceneDirectorOutput(text: '导演通过'),
      roleOutputs: const [],
      roleplaySession: SceneRoleplaySession(
        chapterId: brief.chapterId,
        sceneId: brief.sceneId,
        sceneTitle: brief.sceneTitle,
        rounds: [
          SceneRoleplayRound(
            round: 1,
            turns: const [],
            arbitration: SceneRoleplayArbitration(
              fact: '角色做出承诺',
              state: '关系推进',
              pressure: '误会未解',
              nextPublicState: '承诺待验证',
              shouldStop: true,
              rawText: '裁决通过',
              acceptedMemoryDeltas: [
                CharacterMemoryDelta(
                  deltaId: 'delta-accepted',
                  characterId: 'character-1',
                  kind: CharacterMemoryDeltaKind.intention,
                  content: '会在黎明前兑现承诺',
                  acl: VisibilityAcl.characters({'character-1'}),
                  sourceRound: 1,
                  sourceTurnId: 'turn-1',
                  accepted: true,
                ),
              ],
            ),
          ),
        ],
      ),
      prose: SceneProseDraft(text: prose, attempt: 1),
      review: const SceneReviewResult(
        judge: SceneReviewPassResult(
          status: SceneReviewStatus.pass,
          reason: '通过',
          rawText: '',
        ),
        consistency: SceneReviewPassResult(
          status: SceneReviewStatus.pass,
          reason: '一致',
          rawText: '',
        ),
        decision: SceneReviewDecision.pass,
      ),
      proseAttempts: 1,
      softFailureCount: 0,
      qualityScore: const SceneQualityScore(
        overall: 94,
        prose: 96,
        coherence: 96,
        character: 96,
        completeness: 96,
        summary: '质量通过',
      ),
      polishCanonEvidence: preQuality.polishCanonEvidence,
      storyMechanicsEvidence: preQuality.storyMechanicsEvidence,
      productionPreQualityEvidence: preQuality.toJson(),
    );
  }
}

class _BatchDraftStorage extends CachedProjectStorage
    implements AppDraftStorage {
  _BatchDraftStorage() : super(InMemoryAppDraftStorage());
}

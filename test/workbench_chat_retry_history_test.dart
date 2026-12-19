import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/llm/pi/pi_sidecar_client.dart';
import 'package:novel_writer/app/logging/app_event_log.dart';
import 'package:novel_writer/app/state/app_ai_history_store.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_scene_context_store.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_version_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/features/author_feedback/data/author_feedback_store.dart';
import 'package:novel_writer/features/workbench/domain/workbench_orchestrator.dart';

import 'test_support/test_registry.dart';

class _TimeoutThenReplyPiSidecarClient implements PiSidecarClient {
  final List<String> sentMessages = [];
  int chatCalls = 0;

  @override
  bool get isSupported => true;

  @override
  Future<PiSidecarHealth> health({String? projectId}) async =>
      const PiSidecarHealth(available: true);

  @override
  Future<List<String>> getRules(String projectId) async => const [];

  @override
  Future<List<String>> setRules(String projectId, List<String> rules) async =>
      rules;

  @override
  Future<String> chat({
    required String sessionKey,
    required String message,
    required String storyContext,
    required String draftExcerpt,
    required int openMarkCount,
    String? projectId,
    List<String>? learnedRules,
    bool enableWebSearch = false,
    PiProviderConfig providerConfig = const PiProviderConfig(),
    void Function(String delta)? onDelta,
    void Function(String status)? onStatus,
  }) async {
    chatCalls++;
    sentMessages.add(message);
    if (chatCalls == 1) {
      throw TimeoutException('第一次等待超时');
    }
    return '重试后的回答';
  }

  @override
  Future<PiCoCreateWorkPlan> coCreateWork({
    required String title,
    String genre = '',
    String premise = '',
    String feedback = '',
    PiCoCreateWorkPlan? previousPlan,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  }) async => const PiCoCreateWorkPlan(
    summary: '',
    scenes: [],
    characters: [],
    worldNodes: [],
  );

  @override
  Future<Map<String, String>> batchRevise({
    required String projectId,
    required String draftText,
    required List<PiBatchRevisionMark> marks,
    required String storyContext,
    List<String>? learnedRules,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  }) async => {for (final mark in marks) mark.id: mark.quotedText};

  @override
  Future<List<String>> runLearningLoop({
    required String projectId,
    required List<PiLearningSample> samples,
    required List<String> existingRules,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  }) async => existingRules;

  @override
  Future<List<PiWebSearchResult>> webSearch({
    required String query,
    int limit = 5,
  }) async => const [];

  @override
  Future<void> resetSession(String sessionKey) async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  test(
    'editorial chat retry shows one turn and submits one user message per click',
    () async {
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '长篇');
      workspace.createScene('第 1 章');
      final settings = registry.resolve<AppSettingsStore>();
      await settings.save(
        providerName: '测试模型',
        baseUrl: 'https://example.test/v1',
        model: 'gpt-4.1-mini',
        apiKey: 'fixture-key',
      );
      final pi = _TimeoutThenReplyPiSidecarClient();
      final orchestrator = WorkbenchOrchestrator(
        draftStore: registry.resolve<AppDraftStore>(),
        versionStore: registry.resolve<AppVersionStore>(),
        settingsStore: settings,
        workspaceStore: workspace,
        historyStore: registry.resolve<AppAiHistoryStore>(),
        sceneContextStore: registry.resolve<AppSceneContextStore>(),
        authorFeedbackStore: registry.resolve<AuthorFeedbackStore>(),
        eventLog: registry.resolve<AppEventLog>(),
        piSidecarClient: pi,
      );
      addTearDown(pi.dispose);

      final first = await orchestrator.sendEditorialChatMessage(
        '请审阅这一章。',
        openMarkCount: 0,
      );
      expect(first, isFalse);
      expect(orchestrator.chatMessages, isEmpty);
      expect(orchestrator.chatFailedPrompt, '请审阅这一章。');
      expect(pi.chatCalls, 1);

      final retry = await orchestrator.sendEditorialChatMessage(
        orchestrator.chatFailedPrompt!,
        openMarkCount: 0,
      );
      expect(retry, isTrue);
      expect(orchestrator.chatError, isNull);
      expect(orchestrator.chatFailedPrompt, isNull);
      expect(pi.chatCalls, 2);
      expect(pi.sentMessages, ['请审阅这一章。', '请审阅这一章。']);
      expect(
        [
          for (final message in orchestrator.chatMessages)
            (message.isUser, message.text),
        ],
        [(true, '请审阅这一章。'), (false, '重试后的回答')],
      );
    },
  );
}

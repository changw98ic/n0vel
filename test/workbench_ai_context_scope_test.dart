import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/llm/app_llm_client.dart';
import 'package:novel_writer/app/llm/pi/pi_sidecar_client.dart';
import 'package:novel_writer/app/logging/app_event_log.dart';
import 'package:novel_writer/app/state/app_scene_context_store.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/features/workbench/data/workbench_ai_controller.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_ai_revision_helpers.dart';

import 'test_support/fake_app_llm_client.dart';
import 'test_support/test_registry.dart';

class _CapturingPiSidecarClient implements PiSidecarClient {
  String? lastStoryContext;
  String? lastChatMessage;
  String? lastChatDraftExcerpt;
  List<PiBatchRevisionMark> lastMarks = const [];
  Object? chatError;
  Object? batchError;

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
    lastStoryContext = storyContext;
    lastChatMessage = message;
    lastChatDraftExcerpt = draftExcerpt;
    if (chatError != null) throw chatError!;
    return '修订建议';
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
  }) async {
    lastStoryContext = storyContext;
    lastMarks = List.of(marks);
    if (batchError != null) throw batchError!;
    return {for (final mark in marks) mark.id: '${mark.quotedText}（改）'};
  }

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
  Future<WorkbenchAiController> controllerFor(
    ServiceRegistry registry,
    AppWorkspaceStore workspace,
    AppSettingsStore settings,
    PiSidecarClient? pi,
  ) async {
    final controller = WorkbenchAiController(
      settingsStore: settings,
      workspaceStore: workspace,
      eventLog: registry.resolve<AppEventLog>(),
      piSidecarClient: pi,
    );
    return controller;
  }

  test(
    'editorial chat and batch revision include only scene-relevant story context',
    () async {
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '长篇');
      workspace.createScene('第 16 章 末班车');
      final scene = workspace.currentSceneOrNull!;
      final linked = workspace.createCharacter(name: '柳溪', summary: '站台值班员');
      workspace.setCharacterSceneLinked(
        characterId: linked.id,
        sceneId: scene.id,
        linked: true,
      );
      workspace.createCharacter(name: '沈渡', summary: '夜班司机');
      workspace.createCharacter(name: '林雪', summary: '不应出现的无关角色设定');
      final currentOutline = workspace.createWorldNode(
        title: '第 16 章 细纲',
        type: '细纲',
        summary: '本场细纲：柳溪在站台等末班车。',
      );
      workspace.setPinnedOutlineNodeId(
        sceneId: scene.id,
        nodeId: currentOutline!.id,
      );
      workspace.createWorldNode(
        title: '末班车规则',
        type: '规则',
        summary: '末班车规则：零点后不再停车。',
      );
      workspace.createWorldNode(title: '海盗王', type: '设定', summary: '无关设定标记');
      for (var index = 0; index < 120; index++) {
        workspace.createWorldNode(
          title: '第 ${index + 17} 章 细纲',
          type: '细纲',
          summary: '远期细纲首段 ${index + 1}：不应出现在本场请求。',
        );
      }
      workspace.createWorldNode(
        title: '第 137 章 末章细纲',
        type: '细纲',
        summary: '末章独有细纲标记',
      );
      const prose =
          '柳溪站在站台边。沈渡问：“末班车规则是什么？”\n'
          '“你今晚能赶上末班车吗？”柳溪问。\n'
          '“我尽量赶回来。”沈渡说。';
      final settings = registry.resolve<AppSettingsStore>();
      await settings.save(
        providerName: '测试模型',
        baseUrl: 'https://example.test/v1',
        model: 'gpt-4.1-mini',
        apiKey: 'fixture-key',
      );
      final pi = _CapturingPiSidecarClient();
      final controller = await controllerFor(registry, workspace, settings, pi);
      final metadata = controller.buildRequestMetadata(
        settings: settings.snapshot,
        sceneContext: registry.resolve<AppSceneContextStore>().snapshot,
      );

      final chatReply = await controller.requestEditorialChatReply(
        history: const [EditorialChatMessage(isUser: true, text: '请核对这两句对白。')],
        metadata: metadata,
        draftText: prose,
        openMarkCount: 2,
        hasPiAuthModels: true,
      );
      expect(chatReply, '修订建议');
      expect(pi.lastStoryContext, contains('柳溪'));
      expect(pi.lastStoryContext, contains('沈渡'));
      expect(pi.lastStoryContext, contains('第 16 章 细纲'));
      expect(pi.lastStoryContext, contains('本场细纲'));
      expect(pi.lastStoryContext, contains('末班车规则'));
      expect(pi.lastStoryContext, isNot(contains('林雪')));
      expect(pi.lastStoryContext, isNot(contains('不应出现的无关角色设定')));
      expect(pi.lastStoryContext, isNot(contains('海盗王')));
      expect(pi.lastStoryContext, isNot(contains('远期细纲首段')));
      expect(pi.lastStoryContext, isNot(contains('末章独有细纲标记')));

      final firstStart = prose.indexOf('“你今晚');
      final firstEnd = prose.indexOf('”', firstStart) + 1;
      final secondStart = prose.indexOf('“我尽量');
      final secondEnd = prose.indexOf('”', secondStart) + 1;
      final blocks = await controller.requestSelectionReviewBlocks(
        prose,
        [
          WorkbenchAiSelectionDraft(
            start: firstStart,
            end: firstEnd,
            prompt: '核对对白',
          ),
          WorkbenchAiSelectionDraft(
            start: secondStart,
            end: secondEnd,
            prompt: '核对结尾',
          ),
        ],
        metadata,
        null,
        hasPiAuthModels: true,
      );
      expect(blocks, hasLength(2));
      expect(pi.lastMarks, hasLength(2));
      expect(pi.lastStoryContext, contains('柳溪'));
      expect(pi.lastStoryContext, contains('第 16 章 细纲'));
      expect(pi.lastStoryContext, isNot(contains('林雪')));
      expect(pi.lastStoryContext, isNot(contains('远期细纲首段')));
      expect(pi.lastStoryContext, isNot(contains('末章独有细纲标记')));
    },
  );

  test(
    'pronoun prose keeps characters and places named in the current scene plan',
    () async {
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '长篇');
      workspace.createScene('第 16 章 末班车');
      workspace.updateCurrentSceneSummary('她在码头等陆沉，末班车还没来。');
      final scene = workspace.currentSceneOrNull!;
      final outline = workspace.createWorldNode(
        title: '第 16 章 细纲',
        type: '细纲',
        summary: '本场细纲：她在码头等陆沉。',
      );
      workspace.setPinnedOutlineNodeId(sceneId: scene.id, nodeId: outline!.id);
      workspace.createCharacter(name: '陆沉', summary: '陆沉人物设定标记');
      workspace.createCharacter(name: '林雪', summary: '无关人物设定标记');
      workspace.createWorldNode(title: '码头', type: '地点', summary: '码头设定标记');
      const prose = '她望着江面，低声问：“你今晚能赶上末班车吗？”';
      final settings = registry.resolve<AppSettingsStore>();
      await settings.save(
        providerName: '测试模型',
        baseUrl: 'https://example.test/v1',
        model: 'gpt-4.1-mini',
        apiKey: 'fixture-key',
      );
      final pi = _CapturingPiSidecarClient();
      final controller = await controllerFor(registry, workspace, settings, pi);
      final metadata = controller.buildRequestMetadata(
        settings: settings.snapshot,
        sceneContext: registry.resolve<AppSceneContextStore>().snapshot,
      );
      await controller.requestEditorialChatReply(
        history: const [EditorialChatMessage(isUser: true, text: '核对这一段。')],
        metadata: metadata,
        draftText: prose,
        openMarkCount: 0,
        hasPiAuthModels: true,
      );
      expect(pi.lastStoryContext, contains('陆沉人物设定标记'));
      expect(pi.lastStoryContext, contains('码头设定标记'));
      expect(pi.lastStoryContext, isNot(contains('无关人物设定标记')));
    },
  );

  test(
    'context overflow reports the service range and adjustable options',
    () async {
      const detail =
          'exceed_context_size_error: request (17805 tokens) exceeds the '
          'available context size (16384 tokens)';
      final llm = FakeAppLlmClient(
        responder: (_) => const AppLlmChatResult.failure(
          failureKind: AppLlmFailureKind.server,
          statusCode: 400,
          detail: detail,
        ),
      );
      final registry = createTestRegistry(llmClient: llm);
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '长篇');
      workspace.createScene('第 16 章 末班车');
      final settings = registry.resolve<AppSettingsStore>();
      await settings.save(
        providerName: '测试模型',
        baseUrl: 'https://example.test/v1',
        model: 'gpt-4.1-mini',
        apiKey: 'fixture-key',
      );
      final controller = await controllerFor(
        registry,
        workspace,
        settings,
        null,
      );
      final metadata = controller.buildRequestMetadata(
        settings: settings.snapshot,
        sceneContext: registry.resolve<AppSceneContextStore>().snapshot,
      );
      await expectLater(
        controller.requestEditorialChatReply(
          history: const [EditorialChatMessage(isUser: true, text: '核对全文。')],
          metadata: metadata,
          draftText: '柳溪站在站台边。',
          openMarkCount: 0,
        ),
        throwsA(
          isA<AiRequestException>()
              .having((error) => error.title, 'title', contains('上下文'))
              .having((error) => error.message, 'message', contains(detail))
              .having((error) => error.message, 'message', contains('缩小选区'))
              .having((error) => error.message, 'message', contains('模型')),
        ),
      );
    },
  );

  test(
    'Pi context overflow is reported with the same actionable message',
    () async {
      const detail =
          'exceed_context_size_error: request (20000 tokens) exceeds the '
          'available context size (16384 tokens)';
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '长篇');
      workspace.createScene('第 16 章 末班车');
      final settings = registry.resolve<AppSettingsStore>();
      await settings.save(
        providerName: '测试模型',
        baseUrl: 'https://example.test/v1',
        model: 'gpt-4.1-mini',
        apiKey: 'fixture-key',
      );
      final pi = _CapturingPiSidecarClient()..chatError = Exception(detail);
      final controller = await controllerFor(registry, workspace, settings, pi);
      final metadata = controller.buildRequestMetadata(
        settings: settings.snapshot,
        sceneContext: registry.resolve<AppSceneContextStore>().snapshot,
      );
      await expectLater(
        controller.requestEditorialChatReply(
          history: const [EditorialChatMessage(isUser: true, text: '核对全文。')],
          metadata: metadata,
          draftText: '柳溪站在站台边。',
          openMarkCount: 0,
          hasPiAuthModels: true,
        ),
        throwsA(
          isA<AiRequestException>()
              .having((error) => error.title, 'title', contains('上下文'))
              .having((error) => error.message, 'message', contains(detail))
              .having((error) => error.message, 'message', contains('缩小选区')),
        ),
      );
    },
  );
}

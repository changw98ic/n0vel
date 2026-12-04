import 'dart:convert';
import 'dart:math' as math;

import '../../../app/logging/app_event_log.dart';
import '../../../app/logging/app_event_log_privacy.dart';
import '../../../app/llm/app_llm_client.dart';
import '../../../app/llm/app_product_prompt_registry.dart';
import '../../../app/llm/pi/learning_loop_store.dart';
import '../../../app/llm/pi/pi_sidecar_client.dart';
import '../../../app/state/app_scene_context_store.dart';
import '../../../app/state/app_settings_store.dart';
import '../../../app/state/app_simulation_store.dart';
import '../../../app/state/app_workspace_store.dart';
import '../presentation/workbench_ai_revision_helpers.dart';

class EditorialChatMessage {
  const EditorialChatMessage({required this.isUser, required this.text});

  final bool isUser;
  final String text;
}

class AiRequestMetadata {
  const AiRequestMetadata({
    required this.providerSummary,
    required this.endpointLabel,
    required this.styleSummary,
    required this.sceneSummary,
    required this.characterSummary,
    required this.worldSummary,
    this.simulationSummary = '',
  });

  final String providerSummary;
  final String endpointLabel;
  final String styleSummary;
  final String sceneSummary;
  final String characterSummary;
  final String worldSummary;
  final String simulationSummary;
}

class AiRequestException implements Exception {
  const AiRequestException({required this.title, required this.message});

  final String title;
  final String message;
}

class WorkbenchAiController {
  WorkbenchAiController({
    required this.settingsStore,
    required this.workspaceStore,
    required this.eventLog,
    this.piSidecarClient,
    this.learningLoopStore,
  });

  final AppSettingsStore settingsStore;
  final AppWorkspaceStore workspaceStore;
  final AppEventLog eventLog;
  final PiSidecarClient? piSidecarClient;
  final LearningLoopStore? learningLoopStore;

  bool get isPiSidecarActive =>
      piSidecarClient != null && piSidecarClient!.isSupported;

  bool isPiAuthorized({required bool hasPiAuthModels}) {
    if (!isPiSidecarActive) return false;
    final s = settingsStore.snapshot;
    if (s.aiConnectionMode != AiConnectionMode.byok) return false;
    if (settingsStore.hasAnyReadyConfiguration &&
        !settingsStore.hasPersistenceIssue) {
      return true;
    }
    return hasPiAuthModels;
  }

  PiProviderConfig buildPiProviderConfig({required bool hasPiAuthModels}) {
    final s = settingsStore.snapshot;
    if (s.aiConnectionMode == AiConnectionMode.byok &&
        settingsStore.hasAnyReadyConfiguration &&
        !settingsStore.hasPersistenceIssue) {
      return PiProviderConfig(
        provider: s.providerName.trim().toLowerCase(),
        model: s.model.trim(),
        apiKey: s.apiKey.trim(),
        baseUrl: s.baseUrl.trim(),
      );
    }
    if (s.aiConnectionMode == AiConnectionMode.byok && hasPiAuthModels) {
      return const PiProviderConfig(usePiAuth: true);
    }
    return const PiProviderConfig();
  }

  String _composeStoryContext(AiRequestMetadata metadata) {
    final characters = workspaceStore.characters
        .map(
          (c) =>
              '${c.name}${c.role.isNotEmpty ? '（${c.role}）' : ''}'
              '${c.summary.isNotEmpty ? '：${c.summary}' : (c.note.isNotEmpty ? '：${c.note}' : '')}',
        )
        .join('\n');
    final worldNodes = workspaceStore.worldNodes
        .map(
          (w) =>
              '${w.title}${w.type.isNotEmpty ? '（${w.type}）' : ''}'
              '${w.summary.isNotEmpty ? '：${w.summary}' : (w.ruleSummary.isNotEmpty ? '：${w.ruleSummary}' : '')}',
        )
        .join('\n');
    return [
      if (metadata.sceneSummary.isNotEmpty) '场景：${metadata.sceneSummary}',
      if (metadata.styleSummary.isNotEmpty) '风格：${metadata.styleSummary}',
      if (characters.isNotEmpty) '角色设定：\n$characters',
      if (worldNodes.isNotEmpty) '世界观设定：\n$worldNodes',
    ].join('\n\n');
  }

  AiRequestMetadata buildRequestMetadata({
    required AppSettingsSnapshot settings,
    required AppSceneContextSnapshot sceneContext,
    AppSimulationSnapshot? simulation,
  }) {
    final (providerSummary, endpoint) = switch (settings.aiConnectionMode) {
      AiConnectionMode.byok => () {
        final baseUrl = settings.baseUrl.trim();
        final host = Uri.tryParse(baseUrl)?.host;
        return (
          '${settings.providerName} · ${settings.model}',
          host != null && host.isNotEmpty ? host : baseUrl,
        );
      }(),
      AiConnectionMode.agyAcp => (
        'AGY ACP · ${settings.agyAcpModel.trim().isEmpty ? '默认模型' : settings.agyAcpModel.trim()}',
        '本地 AGY ACP',
      ),
      AiConnectionMode.n0velAccountFree => () {
        final gatewayUrl = settings.accountGatewayUrl.trim();
        final host = Uri.tryParse(gatewayUrl)?.host;
        return (
          'n0vel 免费账号',
          host != null && host.isNotEmpty ? host : gatewayUrl,
        );
      }(),
    };
    final simulationSummary = switch (simulation) {
      null => '',
      AppSimulationSnapshot(status: SimulationStatus.none) => '还没有 AI 试写记录',
      AppSimulationSnapshot(
        status: SimulationStatus.running,
        :final headline,
        :final stageSummary,
      ) =>
        '$headline · $stageSummary',
      AppSimulationSnapshot(:final headline, :final summary) =>
        '$headline · $summary',
    };
    final currentGoal = workspaceStore.currentSceneOrNull?.summary.trim() ?? '';
    final effectiveSceneSummary = currentGoal.isEmpty
        ? sceneContext.sceneSummary
        : sceneContext.sceneSummary.isEmpty
        ? '本场目标：$currentGoal'
        : '${sceneContext.sceneSummary}\n本场目标：$currentGoal';
    return AiRequestMetadata(
      providerSummary: providerSummary,
      endpointLabel: endpoint,
      styleSummary: activeStyleSummary(),
      sceneSummary: effectiveSceneSummary,
      characterSummary: sceneContext.characterSummary,
      worldSummary: sceneContext.worldSummary,
      simulationSummary: simulationSummary,
    );
  }

  String activeStyleSummary() {
    if (workspaceStore.styleIntensity <= 0) {
      return '未启用动态风格';
    }
    final profile = workspaceStore.selectedStyleProfile;
    if (profile == null) {
      return '未选择动态风格';
    }
    return '${profile.name} · 强度 ${workspaceStore.styleIntensity}';
  }

  static Future<AppLlmChatResult> _dispatchProductCompletionWithStore({
    required AppSettingsStore settingsStore,
    required AppProductPromptInvocation promptInvocation,
    required List<AppLlmChatMessage> messages,
    required Map<String, Object?> resolvedVariables,
  }) {
    // llm-call-site: boundary.workbench.product-request
    return settingsStore.requestAiCompletion(
      messages: messages,
      promptReleaseRef: promptInvocation.promptReleaseRef,
      promptInvocationEvidence: promptInvocation.evidence(
        messages: messages,
        resolvedVariables: resolvedVariables,
      ),
      stageId: promptInvocation.stageId,
      callSiteId: promptInvocation.callSiteId,
      variantId: promptInvocation.variantId,
      generationBundleHash: promptInvocation.generationBundleHash,
    );
  }

  Future<AppLlmChatResult> _dispatchProductCompletion({
    required AppProductPromptInvocation promptInvocation,
    required List<AppLlmChatMessage> messages,
    required Map<String, Object?> resolvedVariables,
  }) => _dispatchProductCompletionWithStore(
    settingsStore: settingsStore,
    promptInvocation: promptInvocation,
    messages: messages,
    resolvedVariables: resolvedVariables,
  );

  Future<String> requestEditorialChatReply({
    required List<EditorialChatMessage> history,
    required AiRequestMetadata metadata,
    required String draftText,
    required int openMarkCount,
    bool hasPiAuthModels = false,
    bool enableWebSearch = false,
    String? sessionKey,
    void Function(String delta)? onDelta,
    void Function(String status)? onStatus,
    String? correlationId,
  }) async {
    final excerpt = draftText.length > 4000
        ? '${draftText.substring(0, 4000)}\n…（正文过长，已截取前 4000 字）'
        : draftText;
    final storyContext = _composeStoryContext(metadata);
    final latestUserMessage = history.last.text;

    if (isPiAuthorized(hasPiAuthModels: hasPiAuthModels)) {
      final projectId = workspaceStore.currentProjectId;
      final store = learningLoopStore;
      final learnedRules = store != null && store.isProjectLoaded(projectId)
          ? store.rulesForProject(projectId)
          : null;
      try {
        final reply = await piSidecarClient!.chat(
          sessionKey: sessionKey ?? workspaceStore.currentSceneScopeId,
          projectId: projectId,
          message: latestUserMessage,
          storyContext: storyContext,
          draftExcerpt: excerpt,
          openMarkCount: openMarkCount,
          learnedRules: learnedRules,
          enableWebSearch:
              enableWebSearch || _hasExplicitWebSearchPrefix(latestUserMessage),
          providerConfig: buildPiProviderConfig(
            hasPiAuthModels: hasPiAuthModels,
          ),
          onDelta: onDelta,
          onStatus: onStatus,
        );
        if (reply.isEmpty) {
          throw const AiRequestException(
            title: 'AI 对话失败',
            message: 'Pi 内核未返回内容，请稍后重试或检查模型配置。',
          );
        }
        return reply;
      } on AiRequestException {
        rethrow;
      } catch (error) {
        throw AiRequestException(title: 'Pi 内核对话失败', message: error.toString());
      }
    }

    var effectiveStoryContext = storyContext;
    final sidecar = piSidecarClient;
    final explicitSearch =
        enableWebSearch || _hasExplicitWebSearchPrefix(latestUserMessage);
    if (sidecar != null && sidecar.isSupported && explicitSearch) {
      final searchQuery = _extractExplicitWebSearchQuery(latestUserMessage);
      if (searchQuery.isEmpty) {
        return '请写明想联网查证的具体主题或关键词（例如：「联网查证：唐代长安宵禁制度」）。';
      }
      onStatus?.call('正在联网搜索：$searchQuery');
      try {
        final results = await sidecar.webSearch(query: searchQuery, limit: 5);
        final formatted = results.isNotEmpty
            ? [
                '【实时联网检索结果（系统已通过联网工具实时抓取，请直接基于以下资料回答并附上来源链接，不要声称无法联网）】',
                '检索词：$searchQuery',
                for (var i = 0; i < results.length; i++)
                  '${i + 1}. ${results[i].title}\n   链接：${results[i].url}${results[i].snippet.isNotEmpty ? '\n   摘要：${results[i].snippet}' : ''}',
              ].join('\n')
            : '【实时联网检索结果】检索词「$searchQuery」未返回公开网页结果。';
        effectiveStoryContext = effectiveStoryContext.isEmpty
            ? formatted
            : '$effectiveStoryContext\n\n$formatted';
      } catch (error) {
        final failureNote = '【实时联网检索失败】$error';
        effectiveStoryContext = effectiveStoryContext.isEmpty
            ? failureNote
            : '$effectiveStoryContext\n\n$failureNote';
      }
      onStatus?.call('正在整理检索结果并生成回复…');
    }

    final priorTurns = history.length > 1
        ? history.sublist(math.max(0, history.length - 13), history.length - 1)
        : const <EditorialChatMessage>[];
    final conversationHistory = priorTurns.isEmpty
        ? '（首轮对话）'
        : priorTurns
              .map((msg) => '${msg.isUser ? '作者' : '编辑搭档'}：${msg.text}')
              .join('\n');
    final promptInvocation = AppProductPromptRegistry.current.invocation(
      stageId: 'workbench',
      callSiteId: 'editorial-chat',
    );
    final resolvedVariables = <String, Object?>{
      'storyContext': effectiveStoryContext.isEmpty
          ? '（当前作品暂无额外设定）'
          : effectiveStoryContext,
      'draftExcerpt': excerpt.trim().isEmpty ? '（当前章节暂无正文）' : excerpt,
      'openMarkCount': '$openMarkCount',
      'conversationHistory': conversationHistory,
      'userMessage': latestUserMessage,
    };
    final messages = promptInvocation.render(resolvedVariables).messages;
    final result = await _dispatchProductCompletion(
      promptInvocation: promptInvocation,
      messages: messages,
      resolvedVariables: resolvedVariables,
    );
    if (!result.succeeded) {
      throw buildRequestException(result);
    }
    final text = (result.text ?? '').trim();
    if (text.isEmpty) {
      throw const AiRequestException(
        title: 'AI 对话失败',
        message: '模型返回了空内容，请稍后重试或检查模型配置。',
      );
    }
    return text;
  }

  static bool _hasExplicitWebSearchPrefix(String message) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return false;
    return RegExp(r'^(联网查证|联网搜索|联网查询|联网)[：:\s]').hasMatch(trimmed);
  }

  static String _extractExplicitWebSearchQuery(String message) {
    final keptLines = <String>[
      for (final line in message.split('\n'))
        if (!line.trimLeft().startsWith('关于这段：「')) line,
    ];
    final withoutQuotedProse = keptLines.join(' ');
    final cleaned = withoutQuotedProse
        .replaceFirst(RegExp(r'^\s*(联网查证|联网搜索|联网查询|联网)[：:\s]*'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.length < 2) return '';
    return cleaned.length > 80 ? cleaned.substring(0, 80) : cleaned;
  }

  static Future<PiCoCreateWorkPlan> coCreateWorkViaSettings({
    required AppSettingsStore settingsStore,
    required String title,
    String genre = '',
    String premise = '',
    String feedback = '',
    PiCoCreateWorkPlan? previousPlan,
  }) async {
    final promptInvocation = AppProductPromptRegistry.current.invocation(
      stageId: 'workbench',
      callSiteId: 'editorial-chat',
    );
    final requestText = [
      '请根据以下构想，为一部中文小说共创初始企划，并只输出一个合法 JSON 对象，不要包含 Markdown 代码块或任何额外解释：',
      '{"summary":"作品梗概（100-180字）","scenes":[{"chapterLabel":"第 1 章","title":"章节名","summary":"本场核心目标与冲突"},{"chapterLabel":"第 2 章","title":"章节名","summary":"..."},{"chapterLabel":"第 3 章","title":"章节名","summary":"..."}],"characters":[{"name":"姓名","role":"主角/关键配角","summary":"身份、动机与性格"}],"worldNodes":[{"title":"世界观条目","type":"地点/势力/规则","summary":"简明设定"}]}',
      '作品名：${title.isEmpty ? '未定' : title}',
      if (genre.isNotEmpty) '题材：$genre',
      if (premise.isNotEmpty) '核心灵感：$premise',
      if (previousPlan != null)
        '上一版企划（请在其基础上按要求调整）：\n${jsonEncode(previousPlan.toJson())}',
      if (feedback.isNotEmpty) '作者补充要求：$feedback',
    ].join('\n');
    final resolvedVariables = <String, Object?>{
      'storyContext': '新建作品共创企划',
      'draftExcerpt': '（尚未开始正文写作）',
      'openMarkCount': '0',
      'conversationHistory': '（首轮对话）',
      'userMessage': requestText,
    };
    final messages = promptInvocation.render(resolvedVariables).messages;
    final result = await _dispatchProductCompletionWithStore(
      settingsStore: settingsStore,
      promptInvocation: promptInvocation,
      messages: messages,
      resolvedVariables: resolvedVariables,
    );
    if (!result.succeeded) {
      throw StateError(
        result.detail?.trim().isNotEmpty == true ? result.detail! : 'AI 请求失败',
      );
    }
    final raw = (result.text ?? '').trim();
    final fenced = RegExp(
      r'```(?:json)?\s*([\s\S]*?)```',
      caseSensitive: false,
    ).firstMatch(raw);
    final candidate = fenced != null ? fenced.group(1)!.trim() : raw;
    final start = candidate.indexOf('{');
    final end = candidate.lastIndexOf('}');
    if (start == -1 || end <= start) {
      throw StateError('AI 未返回有效企划结构，请重试。');
    }
    final decoded = jsonDecode(candidate.substring(start, end + 1));
    if (decoded is! Map) {
      throw StateError('AI 企划格式无效，请重试。');
    }
    final scenes = <({String chapterLabel, String title, String summary})>[];
    if (decoded['scenes'] is List) {
      for (final item in decoded['scenes'] as List) {
        if (item is Map) {
          scenes.add((
            chapterLabel: item['chapterLabel']?.toString() ?? '第 1 章',
            title: item['title']?.toString() ?? '未命名章节',
            summary: item['summary']?.toString() ?? '',
          ));
        }
      }
    }
    final characters = <({String name, String role, String summary})>[];
    if (decoded['characters'] is List) {
      for (final item in decoded['characters'] as List) {
        if (item is Map) {
          characters.add((
            name: item['name']?.toString() ?? '',
            role: item['role']?.toString() ?? '角色',
            summary: item['summary']?.toString() ?? '',
          ));
        }
      }
    }
    final worldNodes = <({String title, String type, String summary})>[];
    if (decoded['worldNodes'] is List) {
      for (final item in decoded['worldNodes'] as List) {
        if (item is Map) {
          worldNodes.add((
            title: item['title']?.toString() ?? '',
            type: item['type']?.toString() ?? '设定',
            summary: item['summary']?.toString() ?? '',
          ));
        }
      }
    }
    final plan = PiCoCreateWorkPlan(
      summary: decoded['summary']?.toString().trim() ?? '',
      scenes: scenes,
      characters: characters.where((c) => c.name.trim().isNotEmpty).toList(),
      worldNodes: worldNodes.where((w) => w.title.trim().isNotEmpty).toList(),
    );
    if (!plan.isValid) {
      throw StateError('AI 返回的企划为空，请补充灵感后重试。');
    }
    return plan;
  }

  Future<String> _requestAiOutput({
    required String effectivePrompt,
    required bool continueMode,
    required AiRequestMetadata metadata,
    required String originalText,
    required String previousText,
    required String nextText,
    required String taskType,
    String? correlationId,
  }) async {
    await logEvent(
      category: AppEventLogCategory.ai,
      action: 'ai.chat.request.started',
      status: AppEventLogStatus.started,
      message: 'Started AI chat request.',
      correlationId: correlationId,
      metadata: _aiRequestLogMetadata(
        metadata: metadata,
        prompt: effectivePrompt,
        taskType: taskType,
      ),
    );
    final promptInvocation = AppProductPromptRegistry.current.invocation(
      stageId: 'workbench',
      callSiteId: continueMode ? 'continue' : 'rewrite',
    );
    final resolvedVariables = <String, Object?>{
      'taskType': taskType,
      'effectivePrompt': effectivePrompt,
      'providerSummary': metadata.providerSummary,
      'endpointLabel': metadata.endpointLabel,
      'styleSummary': metadata.styleSummary,
      'sceneSummary': metadata.sceneSummary,
      'characterSummary': metadata.characterSummary,
      'worldSummary': metadata.worldSummary,
      'simulationSummary': metadata.simulationSummary,
      'previousText': previousText,
      'originalText': originalText,
      'nextText': nextText,
    };
    final messages = promptInvocation.render(resolvedVariables).messages;
    final result = await _dispatchProductCompletion(
      promptInvocation: promptInvocation,
      messages: messages,
      resolvedVariables: resolvedVariables,
    );
    if (result.succeeded) {
      final text = result.text!.trim();
      await logEvent(
        category: AppEventLogCategory.ai,
        action: 'ai.chat.request.succeeded',
        status: AppEventLogStatus.succeeded,
        message: 'AI chat request succeeded.',
        correlationId: correlationId,
        metadata: {
          ..._aiRequestLogMetadata(
            metadata: metadata,
            prompt: effectivePrompt,
            taskType: taskType,
            response: text,
          ),
          if (result.latencyMs != null) 'latencyMs': result.latencyMs,
        },
      );
      return text;
    }
    await logEvent(
      category: AppEventLogCategory.ai,
      action: 'ai.chat.request.failed',
      status: AppEventLogStatus.failed,
      message: 'AI chat request failed.',
      correlationId: correlationId,
      level: AppEventLogLevel.error,
      errorCode: result.failureKind?.name,
      errorDetail: result.detail,
      metadata: _aiRequestLogMetadata(
        metadata: metadata,
        prompt: effectivePrompt,
        taskType: taskType,
      ),
    );
    throw buildRequestException(result);
  }

  Future<List<WorkbenchAiReviewBlock>> requestSelectionReviewBlocks(
    String original,
    List<WorkbenchAiSelectionDraft> selections,
    AiRequestMetadata metadata,
    String? correlationId, {
    bool hasPiAuthModels = false,
    void Function(int completed, int total)? onProgress,
  }) async {
    final sorted = List<WorkbenchAiSelectionDraft>.from(selections)
      ..sort((left, right) => left.start.compareTo(right.start));

    if (isPiAuthorized(hasPiAuthModels: hasPiAuthModels) && sorted.isNotEmpty) {
      final projectId = workspaceStore.currentProjectId;
      final store = learningLoopStore;
      final learnedRules = store != null && store.isProjectLoaded(projectId)
          ? store.rulesForProject(projectId)
          : null;
      final marks = <PiBatchRevisionMark>[
        for (var i = 0; i < sorted.length; i += 1)
          PiBatchRevisionMark(
            id: 'mark-$i',
            quotedText: original.substring(sorted[i].start, sorted[i].end),
            prompt: sorted[i].prompt.isEmpty
                ? WorkbenchAiRevisionHelpers.defaultIntent(continueMode: false)
                : sorted[i].prompt,
          ),
      ];
      final revisions = await piSidecarClient!.batchRevise(
        projectId: projectId,
        draftText: original,
        marks: marks,
        storyContext: _composeStoryContext(metadata),
        learnedRules: learnedRules,
        providerConfig: buildPiProviderConfig(hasPiAuthModels: hasPiAuthModels),
      );
      final piBlocks = <WorkbenchAiReviewBlock>[];
      for (var i = 0; i < sorted.length; i += 1) {
        final markId = 'mark-$i';
        final replacement = revisions[markId];
        if (replacement == null) {
          throw AiRequestException(
            title: '批量修订结果不完整',
            message: 'Pi 内核缺少标注 $markId 的修订结果。',
          );
        }
        final originalText = original.substring(sorted[i].start, sorted[i].end);
        piBlocks.add(
          WorkbenchAiReviewBlock(
            blockLabel: '片段 ${i + 1}',
            previousText: WorkbenchAiRevisionHelpers.contextWindow(
              original,
              end: sorted[i].start,
              backwards: true,
            ),
            originalText: originalText,
            nextText: WorkbenchAiRevisionHelpers.contextWindow(
              original,
              start: sorted[i].end,
            ),
            authorPrompt: marks[i].prompt,
            suggestionText: replacement,
            selection: sorted[i],
          ),
        );
      }
      return piBlocks;
    }

    final blocks = <WorkbenchAiReviewBlock>[];
    onProgress?.call(0, sorted.length);
    for (var index = 0; index < sorted.length; index += 1) {
      final previousText = WorkbenchAiRevisionHelpers.contextWindow(
        original,
        end: sorted[index].start,
        backwards: true,
      );
      final originalText = original.substring(
        sorted[index].start,
        sorted[index].end,
      );
      final nextText = WorkbenchAiRevisionHelpers.contextWindow(
        original,
        start: sorted[index].end,
      );
      final prompt = sorted[index].prompt;
      final effectivePrompt = prompt.isEmpty
          ? WorkbenchAiRevisionHelpers.defaultIntent(continueMode: false)
          : prompt;
      final suggestionText = await _requestAiOutput(
        effectivePrompt: effectivePrompt,
        continueMode: false,
        metadata: metadata,
        originalText: originalText,
        previousText: previousText,
        nextText: nextText,
        taskType: '选区改写',
        correlationId: correlationId,
      );
      blocks.add(
        WorkbenchAiReviewBlock(
          blockLabel: '修改块 ${index + 1}',
          previousText: previousText,
          originalText: originalText,
          nextText: nextText,
          authorPrompt: effectivePrompt,
          suggestionText: suggestionText,
          selection: sorted[index],
        ),
      );
      onProgress?.call(index + 1, sorted.length);
    }
    return blocks;
  }

  Future<List<WorkbenchAiReviewBlock>> requestFallbackReviewBlocks({
    required String original,
    required String effectivePrompt,
    required bool continueMode,
    required AiRequestMetadata metadata,
    String? correlationId,
  }) async {
    final suggestionText = await _requestAiOutput(
      effectivePrompt: effectivePrompt,
      continueMode: continueMode,
      metadata: metadata,
      originalText: original,
      previousText: '',
      nextText: '',
      taskType: continueMode ? '续写' : '整段改写',
      correlationId: correlationId,
    );
    return [
      WorkbenchAiReviewBlock(
        blockLabel: continueMode ? '续写块 1' : '修改块 1',
        previousText: '',
        originalText: original,
        nextText: '',
        authorPrompt: effectivePrompt,
        suggestionText: suggestionText,
      ),
    ];
  }

  Future<void> logEvent({
    required AppEventLogCategory category,
    required String action,
    required AppEventLogStatus status,
    required String message,
    String? correlationId,
    AppEventLogLevel level = AppEventLogLevel.info,
    String? errorCode,
    String? errorDetail,
    Map<String, Object?> metadata = const <String, Object?>{},
  }) {
    return eventLog.log(
      level: level,
      category: category,
      action: action,
      status: status,
      message: message,
      correlationId: correlationId,
      projectId: workspaceStore.currentProject.id,
      sceneId: workspaceStore.currentProject.sceneId,
      errorCode: errorCode,
      errorDetail: errorDetail,
      metadata: metadata,
    );
  }

  AiRequestException buildRequestException(AppLlmChatResult result) {
    return switch (result.failureKind) {
      AppLlmFailureKind.unauthorized => const AiRequestException(
        title: 'AI 请求失败：鉴权失败',
        message: '401 / 403：请检查密钥、账号权限或服务端授权状态。',
      ),
      AppLlmFailureKind.timeout => const AiRequestException(
        title: 'AI 请求失败：连接超时',
        message: '模型服务在超时时间内未返回结果，请稍后重试或调大等待时间。',
      ),
      AppLlmFailureKind.modelNotFound => AiRequestException(
        title: 'AI 请求失败：模型不存在',
        message: result.detail?.trim().isNotEmpty == true
            ? result.detail!
            : '当前模型不可用，请检查 model 配置。',
      ),
      AppLlmFailureKind.network => AiRequestException(
        title: 'AI 请求失败：网络错误',
        message: result.detail?.trim().isNotEmpty == true
            ? result.detail!
            : '无法连接到模型服务，请检查网络环境与接口地址。',
      ),
      AppLlmFailureKind.insecureScheme => AiRequestException(
        title: 'AI 请求失败：接口地址不安全',
        message: result.detail?.trim().isNotEmpty == true
            ? result.detail!
            : '请使用 https:// 地址；本地调试仅允许 localhost 或 127.0.0.1 使用 http://。',
      ),
      AppLlmFailureKind.rateLimited => AiRequestException(
        title: 'AI 请求失败：请求受限',
        message: result.detail?.trim().isNotEmpty == true
            ? result.detail!
            : '模型服务暂时限制请求，请稍后重试或降低请求频率。',
      ),
      AppLlmFailureKind.invalidResponse ||
      AppLlmFailureKind.server ||
      AppLlmFailureKind.unsupportedPlatform ||
      null => AiRequestException(
        title: 'AI 请求失败：服务异常',
        message: result.detail?.trim().isNotEmpty == true
            ? result.detail!
            : '模型服务返回了无法解析的响应。',
      ),
    };
  }

  Map<String, Object?> _aiRequestLogMetadata({
    required AiRequestMetadata metadata,
    required String prompt,
    required String taskType,
    String? response,
  }) {
    return {
      'provider': metadata.providerSummary,
      'endpoint': metadata.endpointLabel,
      'taskType': taskType,
      ...AppEventLogPrivacy.textMetadata(field: 'prompt', value: prompt),
      if (response != null)
        ...AppEventLogPrivacy.textMetadata(field: 'response', value: response),
    };
  }
}

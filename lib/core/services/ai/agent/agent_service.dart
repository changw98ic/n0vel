import 'dart:async';

import '../ai_service.dart';
import '../context/context_manager.dart';
import '../models/model_tier.dart';
import '../tools/tool_definition.dart';
import '../tools/tool_registry.dart';

sealed class AgentEvent {
  const AgentEvent();
}

class AgentPlan extends AgentEvent {
  final List<String> steps;

  const AgentPlan(this.steps);
}

class AgentPlanStepStart extends AgentEvent {
  final int stepIndex;
  final int totalSteps;
  final String description;

  const AgentPlanStepStart({
    required this.stepIndex,
    required this.totalSteps,
    required this.description,
  });
}

class AgentPlanStepComplete extends AgentEvent {
  final int stepIndex;
  final bool success;
  final String summary;

  const AgentPlanStepComplete({
    required this.stepIndex,
    required this.success,
    required this.summary,
  });
}

class AgentReflection extends AgentEvent {
  final String target;
  final bool passed;
  final String evaluation;
  final String? feedback;

  const AgentReflection({
    required this.target,
    required this.passed,
    required this.evaluation,
    this.feedback,
  });
}

class AgentRetry extends AgentEvent {
  final int stepIndex;
  final int retryCount;
  final int maxRetries;
  final String reason;

  const AgentRetry({
    required this.stepIndex,
    required this.retryCount,
    required this.maxRetries,
    required this.reason,
  });
}

class AgentThinking extends AgentEvent {
  final String thought;

  const AgentThinking(this.thought);
}

class AgentAction extends AgentEvent {
  final String toolName;
  final Map<String, dynamic> input;

  const AgentAction(this.toolName, this.input);
}

class AgentObservation extends AgentEvent {
  final ToolResult result;

  const AgentObservation(this.result);
}

class AgentResponseChunk extends AgentEvent {
  final String chunk;

  const AgentResponseChunk(this.chunk);
}

class AgentResponse extends AgentEvent {
  final String content;
  final int iterations;
  final int totalInputTokens;
  final int totalOutputTokens;

  const AgentResponse({
    required this.content,
    required this.iterations,
    required this.totalInputTokens,
    required this.totalOutputTokens,
  });
}

class AgentError extends AgentEvent {
  final String error;

  const AgentError(this.error);
}

class AgentService {
  final AIService _aiService;
  final ToolRegistry _toolRegistry;
  final ContextManager _contextManager;

  static const int defaultMaxIterations = 10;

  AgentService({
    required AIService aiService,
    required ToolRegistry toolRegistry,
    required ContextManager contextManager,
  }) : _aiService = aiService,
       _toolRegistry = toolRegistry,
       _contextManager = contextManager;

  Future<AIResponse> orchestrate({
    required String task,
    required AIFunction function,
    ModelTier tier = ModelTier.middle,
    String? systemPrompt,
    String? userPrompt,
    bool useCache = false,
    bool stream = false,
    double temperature = 1.0,
    int? maxTokens,
  }) {
    final prompt = userPrompt ?? task;
    return _aiService.generate(
      prompt: prompt,
      config: AIRequestConfig(
        function: function,
        systemPrompt: systemPrompt,
        userPrompt: prompt,
        overrideTier: tier,
        useCache: useCache,
        stream: stream,
        temperature: temperature,
        maxTokens: maxTokens,
      ),
    );
  }

  Stream<AgentEvent> run({
    required String task,
    required String workId,
    List<String>? allowedTools,
    int? maxIterations,
    ModelTier tier = ModelTier.middle,
    List<ChatMessage>? conversationHistory,
  }) {
    final controller = StreamController<AgentEvent>();
    final maxIter = maxIterations ?? defaultMaxIterations;

    _executeReActLoop(
      controller: controller,
      task: task,
      workId: workId,
      allowedTools: allowedTools,
      maxIterations: maxIter,
      tier: tier,
      conversationHistory: conversationHistory,
    );

    return controller.stream;
  }

  Future<void> _executeReActLoop({
    required StreamController<AgentEvent> controller,
    required String task,
    required String workId,
    required List<String>? allowedTools,
    required int maxIterations,
    required ModelTier tier,
    required List<ChatMessage>? conversationHistory,
  }) async {
    try {
      final tools = _getAvailableTools(allowedTools);
      if (tools.isEmpty) {
        controller.add(const AgentError('没有可用的工具'));
        await controller.close();
        return;
      }

      final toolSchemas = tools.map((tool) => tool.toFunctionSchema()).toList();
      final messages = <ChatMessage>[
        ChatMessage(role: 'system', content: _buildSystemPrompt(tools, workId)),
      ];

      if (conversationHistory != null && conversationHistory.isNotEmpty) {
        for (final message in conversationHistory) {
          if (message.role != 'system') {
            messages.add(message);
          }
        }
      }

      messages.add(ChatMessage(role: 'user', content: task));

      var totalInputTokens = 0;
      var totalOutputTokens = 0;

      for (var i = 0; i < maxIterations; i++) {
        if (messages.length > 4 && _contextManager.needsCompact(messages, '')) {
          final compacted = await _contextManager.compact(
            messages: messages,
            modelName: '',
          );
          messages
            ..clear()
            ..addAll(compacted.recent);
        }

        final response = await _callAI(messages, toolSchemas, tier);
        totalInputTokens += response.inputTokens;
        totalOutputTokens += response.outputTokens;

        messages.add(ChatMessage(role: 'assistant', content: response.content));

        final thinking = response.thinking?.trim();
        if (thinking != null && thinking.isNotEmpty) {
          controller.add(AgentThinking(thinking));
        }

        if (response.toolCalls.isEmpty) {
          controller.add(
            AgentResponse(
              content: response.content,
              iterations: i + 1,
              totalInputTokens: totalInputTokens,
              totalOutputTokens: totalOutputTokens,
            ),
          );
          await controller.close();
          return;
        }

        if (response.content.trim().isNotEmpty) {
          controller.add(AgentThinking(response.content.trim()));
        }

        for (final toolCall in response.toolCalls) {
          controller.add(AgentAction(toolCall.name, toolCall.arguments));
          controller.add(AgentThinking('调用工具: ${toolCall.name}'));

          final tool = _toolRegistry.get(toolCall.name);
          if (tool == null) {
            final result = ToolResult.fail('工具 ${toolCall.name} 不存在');
            controller.add(AgentObservation(result));
            messages.add(
              ChatMessage(
                role: 'tool',
                content: '错误: 工具 ${toolCall.name} 不存在',
                toolCallId: toolCall.id,
              ),
            );
            continue;
          }

          final result = await tool.execute(toolCall.arguments);
          controller.add(AgentObservation(result));

          messages.add(
            ChatMessage(
              role: 'tool',
              content: result.success ? result.output : '错误: ${result.error}',
              toolCallId: toolCall.id,
            ),
          );
        }
      }

      controller.add(AgentError('达到最大迭代次数 ($maxIterations)，任务可能未完成'));
      await controller.close();
    } catch (error) {
      controller.add(AgentError('Agent 执行错误: $error'));
      await controller.close();
    }
  }

  List<ToolDefinition> _getAvailableTools(List<String>? allowedTools) {
    if (allowedTools != null) {
      return allowedTools
          .map((name) => _toolRegistry.get(name))
          .whereType<ToolDefinition>()
          .toList();
    }
    return _toolRegistry.all;
  }

  Future<AIResponse> _callAI(
    List<ChatMessage> messages,
    List<Map<String, dynamic>> toolSchemas,
    ModelTier tier,
  ) {
    final systemMessage = messages
        .where((message) => message.role == 'system')
        .map((message) => message.content)
        .join('\n\n');
    final userMessage = messages
        .where((message) => message.role != 'system')
        .map((message) => '[${message.role}]: ${message.content}')
        .join('\n\n');

    return _aiService.generateWithTools(
      prompt: userMessage,
      config: AIRequestConfig(
        function: AIFunction.chat,
        systemPrompt: systemMessage,
        userPrompt: userMessage,
        overrideTier: tier,
        useCache: false,
        stream: false,
      ),
      tools: toolSchemas,
    );
  }

  String _buildSystemPrompt(List<ToolDefinition> tools, String workId) {
    final buffer = StringBuffer();
    buffer.writeln('你是一位专业的小说写作助手 Agent。');
    buffer.writeln('你可以使用工具来完成任务，也可以直接回复用户。');
    if (workId.isNotEmpty) {
      buffer.writeln('当前作品 ID: $workId');
    } else {
      buffer.writeln('当前没有选中作品。如果用户需要操作特定作品，请先调用 list_works 等工具获取上下文。');
    }
    buffer.writeln();
    buffer.writeln('可用工具:');
    for (final tool in tools) {
      buffer.writeln('- ${tool.name}: ${tool.description}');
    }
    buffer.writeln();
    buffer.writeln('注意事项:');
    buffer.writeln('- 每次只调用一个工具。');
    buffer.writeln('- 如果信息不足，优先搜索或澄清。');
    buffer.writeln('- 最终回复应尽量完整、清晰。');
    return buffer.toString();
  }
}

import 'ai/agent/agent_service.dart';
import 'ai/models/model_tier.dart' show AIFunction, ModelTier;

class WritingAssistWorkflowRunner {
  final AgentService _agentService;

  WritingAssistWorkflowRunner({required AgentService agentService})
    : _agentService = agentService;

  Future<String> generateContinuation(String chapterBody) async {
    final response = await _agentService.orchestrate(
      task: chapterBody,
      function: AIFunction.continuation,
      systemPrompt: _continuationPrompt,
      tier: ModelTier.middle,
    );
    return response.content.trim();
  }

  Future<List<String>> suggestContinuations({
    required String precedingText,
    int count = 3,
  }) async {
    final response = await _agentService.orchestrate(
      task: precedingText,
      function: AIFunction.continuation,
      systemPrompt: '请给出$count个不同方向的续写建议，并使用编号列表返回。',
      tier: ModelTier.middle,
    );
    return _parseNumberedSuggestions(response.content, count);
  }

  List<String> _parseNumberedSuggestions(String content, int expectedCount) {
    final results = <String>[];
    final regex = RegExp(r'(?:^|\n)\s*(?:\d+[.、．)\s]|[一二三四五六七八九十]+[、)])\s*');
    final matches = regex.allMatches(content).toList();

    if (matches.length >= 2) {
      for (
        var i = 0;
        i < matches.length && results.length < expectedCount;
        i++
      ) {
        final start = matches[i].end;
        final end = i + 1 < matches.length
            ? matches[i + 1].start
            : content.length;
        final suggestion = content.substring(start, end).trim();
        if (suggestion.isNotEmpty) {
          results.add(suggestion);
        }
      }
    }

    if (results.isEmpty) {
      final lines = content
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();
      for (final line in lines.take(expectedCount)) {
        results.add(
          line.replaceFirst(
            RegExp(r'^\s*(?:\d+[.、．)\s]|[一二三四五六七八九十]+[、)])\s*'),
            '',
          ),
        );
      }
    }

    return results.take(expectedCount).toList();
  }

  static const _continuationPrompt = '你是小说续写助手。请延续用户提供的内容，保持原有语气和叙事风格。';
}

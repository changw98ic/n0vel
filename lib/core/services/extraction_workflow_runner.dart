import 'dart:convert';

import 'package:flutter/material.dart';

import 'ai/agent/agent_service.dart';
import 'ai/models/model_tier.dart' show AIFunction, ModelTier;
import 'extraction_service.dart';

class ExtractionWorkflowRunner {
  final AgentService _agentService;

  ExtractionWorkflowRunner({required AgentService agentService})
    : _agentService = agentService;

  Future<ExtractionResult> extractFromChapter({
    required String chapterContent,
    required String workId,
  }) async {
    try {
      final response = await _agentService.orchestrate(
        task: chapterContent,
        function: AIFunction.entityExtraction,
        systemPrompt: _systemPrompt,
        tier: ModelTier.middle,
      );
      return _parseExtractionResponse(response.content);
    } catch (error) {
      debugPrint('[ExtractionWorkflowRunner] 提取失败: $error');
      return ExtractionResult.empty();
    }
  }

  ExtractionResult _parseExtractionResponse(String content) {
    try {
      final jsonMatch = RegExp(
        r'```json\s*([\s\S]*?)\s*```',
      ).firstMatch(content);
      final jsonStr = jsonMatch?.group(1) ?? content;
      final json = jsonDecode(jsonStr) as Map<String, dynamic>;

      return ExtractionResult(
        characters: _parseEntities(json, 'characters', 'character'),
        locations: _parseEntities(json, 'locations', 'location'),
        items: _parseEntities(json, 'items', 'item'),
      );
    } catch (_) {
      return ExtractionResult.empty();
    }
  }

  List<ExtractedEntity> _parseEntities(
    Map<String, dynamic> json,
    String key,
    String type,
  ) {
    final list = json[key] as List<dynamic>?;
    if (list == null) {
      return [];
    }

    return list
        .whereType<Map<String, dynamic>>()
        .map(
          (item) => ExtractedEntity(
            name: item['name'] as String? ?? '',
            type: type,
            description: item['description'] as String? ?? '',
            attributes: item['attributes'] as Map<String, dynamic>? ?? const {},
            sourceExcerpt: item['source_excerpt'] as String? ?? '',
          ),
        )
        .where((entity) => entity.name.isNotEmpty)
        .toList();
  }

  static const _systemPrompt = '''
你是小说实体提取助手。请从文本中提取角色、地点、物品等实体，并以 JSON 返回。
返回格式：
{
  "characters": [{"name": "", "description": "", "attributes": {}, "source_excerpt": ""}],
  "locations": [{"name": "", "description": "", "attributes": {}, "source_excerpt": ""}],
  "items": [{"name": "", "description": "", "attributes": {}, "source_excerpt": ""}]
}
只返回 JSON。''';
}

import 'pi_sidecar_client_stub.dart'
    if (dart.library.io) 'pi_sidecar_client_io.dart'
    as impl;

class PiSidecarSkillSummary {
  const PiSidecarSkillSummary({required this.name, required this.label});

  final String name;
  final String label;
}

class PiSidecarHealth {
  const PiSidecarHealth({
    required this.available,
    this.engine = 'pi-sdk',
    this.pid,
    this.skills = const [],
    this.learnedRules = const [],
    this.availableModels = const [],
    this.error,
  });

  final bool available;
  final String engine;
  final int? pid;
  final List<PiSidecarSkillSummary> skills;
  final List<String> learnedRules;
  final List<String> availableModels;
  final String? error;
}

class PiLearningSample {
  const PiLearningSample({
    required this.quoted,
    required this.suggested,
    required this.finalText,
    required this.outcome,
    this.note = '',
  });

  final String quoted;
  final String suggested;
  final String finalText;
  final String outcome;
  final String note;

  Map<String, Object?> toJson() => {
    'quoted': quoted,
    'suggested': suggested,
    'finalText': finalText,
    'outcome': outcome,
    if (note.isNotEmpty) 'note': note,
  };
}

class PiBatchRevisionMark {
  const PiBatchRevisionMark({
    required this.id,
    required this.quotedText,
    required this.prompt,
  });

  final String id;
  final String quotedText;
  final String prompt;

  Map<String, Object?> toJson() => {
    'id': id,
    'quotedText': quotedText,
    'prompt': prompt,
  };
}

class PiCoCreateWorkPlan {
  const PiCoCreateWorkPlan({
    required this.summary,
    required this.scenes,
    required this.characters,
    required this.worldNodes,
  });

  final String summary;
  final List<({String chapterLabel, String title, String summary})> scenes;
  final List<({String name, String role, String summary})> characters;
  final List<({String title, String type, String summary})> worldNodes;

  bool get isValid =>
      summary.trim().isNotEmpty ||
      scenes.isNotEmpty ||
      characters.isNotEmpty ||
      worldNodes.isNotEmpty;

  Map<String, Object?> toJson() => {
    'summary': summary,
    'scenes': [
      for (final s in scenes)
        {
          'chapterLabel': s.chapterLabel,
          'title': s.title,
          'summary': s.summary,
        },
    ],
    'characters': [
      for (final c in characters)
        {'name': c.name, 'role': c.role, 'summary': c.summary},
    ],
    'worldNodes': [
      for (final w in worldNodes)
        {'title': w.title, 'type': w.type, 'summary': w.summary},
    ],
  };
}

class PiWebSearchResult {
  const PiWebSearchResult({
    required this.title,
    required this.url,
    required this.snippet,
  });

  final String title;
  final String url;
  final String snippet;
}

class PiProviderConfig {
  const PiProviderConfig({
    this.provider,
    this.model,
    this.apiKey,
    this.baseUrl,
    this.usePiAuth = false,
  });

  final String? provider;
  final String? model;
  final String? apiKey;
  final String? baseUrl;
  final bool usePiAuth;

  Map<String, Object?> toJson() => {
    if (provider != null && provider!.isNotEmpty) 'provider': provider,
    if (model != null && model!.isNotEmpty) 'model': model,
    if (apiKey != null && apiKey!.isNotEmpty) 'apiKey': apiKey,
    if (baseUrl != null && baseUrl!.isNotEmpty) 'baseUrl': baseUrl,
    if (usePiAuth) 'usePiAuth': true,
  };
}

abstract interface class PiSidecarClient {
  bool get isSupported;

  Future<PiSidecarHealth> health({String? projectId});

  Future<List<String>> getRules(String projectId);

  Future<List<String>> setRules(String projectId, List<String> rules);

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
  });

  Future<PiCoCreateWorkPlan> coCreateWork({
    required String title,
    String genre = '',
    String premise = '',
    String feedback = '',
    PiCoCreateWorkPlan? previousPlan,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  });

  Future<Map<String, String>> batchRevise({
    required String projectId,
    required String draftText,
    required List<PiBatchRevisionMark> marks,
    required String storyContext,
    List<String>? learnedRules,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  });

  Future<List<String>> runLearningLoop({
    required String projectId,
    required List<PiLearningSample> samples,
    required List<String> existingRules,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  });

  Future<List<PiWebSearchResult>> webSearch({
    required String query,
    int limit = 5,
  });

  Future<void> resetSession(String sessionKey);

  Future<void> dispose();
}

PiSidecarClient createPiSidecarClient() => impl.createPlatformPiSidecarClient();

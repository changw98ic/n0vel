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
    this.skills = const [],
    this.learnedRules = const [],
    this.availableModels = const [],
    this.error,
  });

  final bool available;
  final String engine;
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

class PiProviderConfig {
  const PiProviderConfig({
    this.provider,
    this.model,
    this.apiKey,
    this.baseUrl,
  });

  final String? provider;
  final String? model;
  final String? apiKey;
  final String? baseUrl;

  Map<String, Object?> toJson() => {
    if (provider != null && provider!.isNotEmpty) 'provider': provider,
    if (model != null && model!.isNotEmpty) 'model': model,
    if (apiKey != null && apiKey!.isNotEmpty) 'apiKey': apiKey,
    if (baseUrl != null && baseUrl!.isNotEmpty) 'baseUrl': baseUrl,
  };
}

abstract interface class PiSidecarClient {
  bool get isSupported;

  Future<PiSidecarHealth> health({String? projectId});

  Future<String> chat({
    required String sessionKey,
    required String message,
    required String storyContext,
    required String draftExcerpt,
    required int openMarkCount,
    String? projectId,
    List<String> learnedRules = const [],
    PiProviderConfig providerConfig = const PiProviderConfig(),
    void Function(String delta)? onDelta,
  });

  Future<List<String>> runLearningLoop({
    required String projectId,
    required List<PiLearningSample> samples,
    required List<String> existingRules,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  });

  Future<void> resetSession(String sessionKey);

  Future<void> dispose();
}

PiSidecarClient createPiSidecarClient() => impl.createPlatformPiSidecarClient();

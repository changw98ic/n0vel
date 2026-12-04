import 'pi_sidecar_client.dart';

class _UnsupportedPiSidecarClient implements PiSidecarClient {
  @override
  bool get isSupported => false;

  @override
  Future<PiSidecarHealth> health({String? projectId}) async =>
      const PiSidecarHealth(available: false, error: '当前平台不支持本地 Pi Sidecar');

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
  }) {
    throw UnsupportedError(
      'Pi Sidecar is only supported on desktop platforms.',
    );
  }

  @override
  Future<PiCoCreateWorkPlan> coCreateWork({
    required String title,
    String genre = '',
    String premise = '',
    String feedback = '',
    PiCoCreateWorkPlan? previousPlan,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  }) {
    throw UnsupportedError(
      'Pi Sidecar is only supported on desktop platforms.',
    );
  }

  @override
  Future<Map<String, String>> batchRevise({
    required String projectId,
    required String draftText,
    required List<PiBatchRevisionMark> marks,
    required String storyContext,
    List<String>? learnedRules,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  }) {
    throw UnsupportedError(
      'Pi Sidecar is only supported on desktop platforms.',
    );
  }

  @override
  Future<List<String>> runLearningLoop({
    required String projectId,
    required List<PiLearningSample> samples,
    required List<String> existingRules,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  }) {
    throw UnsupportedError(
      'Pi Sidecar is only supported on desktop platforms.',
    );
  }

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

PiSidecarClient createPlatformPiSidecarClient() =>
    _UnsupportedPiSidecarClient();

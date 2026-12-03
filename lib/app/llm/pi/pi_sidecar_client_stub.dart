import 'pi_sidecar_client.dart';

class _UnsupportedPiSidecarClient implements PiSidecarClient {
  @override
  bool get isSupported => false;

  @override
  Future<PiSidecarHealth> health({String? projectId}) async =>
      const PiSidecarHealth(available: false, error: '当前平台不支持本地 Pi Sidecar');

  @override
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
  }) {
    throw UnsupportedError('Pi Sidecar is only supported on desktop platforms.');
  }

  @override
  Future<List<String>> runLearningLoop({
    required String projectId,
    required List<PiLearningSample> samples,
    required List<String> existingRules,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  }) async => existingRules;

  @override
  Future<void> resetSession(String sessionKey) async {}

  @override
  Future<void> dispose() async {}
}

PiSidecarClient createPlatformPiSidecarClient() =>
    _UnsupportedPiSidecarClient();

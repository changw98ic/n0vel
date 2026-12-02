import '../state/settings/settings_models.dart';
import 'acp/agy_acp_llm_client.dart';
import 'acp/agy_acp_process_manager.dart';
import 'app_llm_client_contract.dart';
import 'app_llm_client_types.dart';

final class AppLlmConnectionRouter
    implements
        AppLlmClient,
        AppLlmSinglePhysicalDispatchCapability,
        AppLlmPhysicalDispatchLifecycle {
  AppLlmConnectionRouter({
    required this.byokClient,
    required this.agyAcpClient,
    required this.managedAccountClient,
    required this.connectionMode,
    required this.agyAcpModel,
    this.agyAcpExecutablePath,
    this.agyAcpProbeManager,
  });

  final AppLlmClient byokClient;
  final AppLlmClient agyAcpClient;
  final AppLlmClient managedAccountClient;
  final AiConnectionMode Function() connectionMode;
  final String Function() agyAcpModel;
  final String Function()? agyAcpExecutablePath;
  final AgyAcpProcessManager? agyAcpProbeManager;
  Future<void>? _shutdown;

  @override
  bool get supportsSinglePhysicalDispatch =>
      connectionMode() == AiConnectionMode.byok &&
      appLlmClientSupportsSinglePhysicalDispatch(byokClient);

  @override
  Future<AppLlmChatResult> chat(AppLlmChatRequest request) async {
    final (client, routedRequest) = _route(request);
    // llm-call-site: boundary.connection-router.chat-dispatch
    return client.chat(routedRequest);
  }

  @override
  Stream<String> chatStream(AppLlmChatRequest request) {
    final (client, routedRequest) = _route(request);
    // llm-call-site: boundary.connection-router.stream
    return client.chatStream(routedRequest);
  }

  (AppLlmClient, AppLlmChatRequest) _route(AppLlmChatRequest request) {
    if (_shutdown != null) {
      throw const AppLlmPhysicalDispatchPreflightException(
        'client-shutdown',
        'AI 连接正在关闭，请稍后重试。',
      );
    }
    validateAppLlmSinglePhysicalDispatchCapability(
      client: this,
      request: request,
    );
    return switch (connectionMode()) {
      AiConnectionMode.byok => (byokClient, request),
      AiConnectionMode.agyAcp => (_currentAgyClient, _withAgyModel(request)),
      AiConnectionMode.n0velAccountFree => (managedAccountClient, request),
    };
  }

  AppLlmClient get _currentAgyClient {
    final path = agyAcpExecutablePath?.call().trim();
    final client = agyAcpClient;
    return client is AgyAcpLlmClient && path != null && path.isNotEmpty
        ? client.forPath(path)
        : client;
  }

  AppLlmChatRequest _withAgyModel(AppLlmChatRequest request) {
    if (request.model.isNotEmpty) return request;
    final model = agyAcpModel();
    if (model.isEmpty) return request;
    return AppLlmChatRequest(
      baseUrl: request.baseUrl,
      apiKey: request.apiKey,
      model: model,
      timeout: request.timeout,
      maxTokens: request.maxTokens,
      messages: request.messages,
      provider: request.provider,
      onPartialText: request.onPartialText,
      formalCacheIdentity: request.formalCacheIdentity,
      formalDispatchIdentity: request.formalDispatchIdentity,
      preferStreaming: request.preferStreaming,
      physicalDispatchPolicy: request.physicalDispatchPolicy,
      dispatchEvidenceNonce: request.dispatchEvidenceNonce,
      formalDispatchPermit: request.formalDispatchPermitForTransport,
    );
  }

  @override
  Future<void> shutdownPhysicalDispatches() => _shutdown ??= Future.wait<void>([
    shutdownAppLlmClientPhysicalDispatches(byokClient),
    shutdownAppLlmClientPhysicalDispatches(agyAcpClient),
    if (agyAcpProbeManager case final manager?) manager.shutdown(),
    shutdownAppLlmClientPhysicalDispatches(managedAccountClient),
  ]).whenComplete(() => _shutdown = null);

  Future<void> shutdownAgyAcpPath(String path) async {
    final client = agyAcpClient;
    await Future.wait<void>([
      if (client is AgyAcpLlmClient)
        client.shutdownPath(path)
      else if (path.trim().isEmpty)
        shutdownAppLlmClientPhysicalDispatches(client),
      if (agyAcpProbeManager case final manager?) manager.shutdownPath(path),
    ]);
  }
}

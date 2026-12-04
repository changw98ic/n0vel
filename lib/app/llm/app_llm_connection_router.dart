import '../state/settings/settings_models.dart';
import 'acp/acp_llm_client.dart';
import 'app_llm_client_contract.dart';
import 'app_llm_client_types.dart';

final class AppLlmConnectionRouter
    implements
        AppLlmClient,
        AppLlmSinglePhysicalDispatchCapability,
        AppLlmPhysicalDispatchLifecycle {
  AppLlmConnectionRouter({
    required this.byokClient,
    required this.acpClients,
    required this.acpAgent,
    required this.managedAccountClient,
    required this.connectionMode,
    required this.acpModel,
    this.acpExecutablePath,
  });

  final AppLlmClient byokClient;
  final Map<AcpAgent, AppLlmClient> acpClients;
  final AcpAgent Function() acpAgent;
  final AppLlmClient managedAccountClient;
  final AiConnectionMode Function() connectionMode;
  final String Function() acpModel;
  final String Function()? acpExecutablePath;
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
      AiConnectionMode.acp => (_currentAcpClient, _withAcpModel(request)),
      AiConnectionMode.n0velAccountFree => (managedAccountClient, request),
    };
  }

  AppLlmClient get _currentAcpClient {
    final path = acpExecutablePath?.call().trim();
    final client = acpClients[acpAgent()]!;
    return client is AcpLlmClient && path != null && path.isNotEmpty
        ? client.forPath(path)
        : client;
  }

  AppLlmChatRequest _withAcpModel(AppLlmChatRequest request) {
    if (request.model.isNotEmpty) return request;
    final model = acpModel();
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
    for (final client in acpClients.values)
      shutdownAppLlmClientPhysicalDispatches(client),
    shutdownAppLlmClientPhysicalDispatches(managedAccountClient),
  ]).whenComplete(() => _shutdown = null);

  Future<void> shutdownAcpPath(AcpAgent agent, String path) async {
    final client = acpClients[agent]!;
    if (client is AcpLlmClient) {
      await client.shutdownPath(path);
    } else if (path.trim().isEmpty) {
      await shutdownAppLlmClientPhysicalDispatches(client);
    }
  }
}

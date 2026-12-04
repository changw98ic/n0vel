import 'acp_agent.dart';
import '../app_llm_client_contract.dart';
import '../app_llm_client_types.dart';
import 'acp_process_manager.dart';

final class AcpLlmClient
    implements AppLlmClient, AppLlmPhysicalDispatchLifecycle {
  const AcpLlmClient({AcpAgent agent = AcpAgent.agy, String? customPath});

  const AcpLlmClient.withProcessManager(
    AcpProcessManager processManager, {
    String? customPath,
  });

  AcpLlmClient forPath(String path) => this;

  Future<void> shutdownPath(String path) async {}

  static const _detail = 'ACP 本地连接仅支持桌面系统。';

  @override
  Future<AppLlmChatResult> chat(AppLlmChatRequest request) async =>
      const AppLlmChatResult.failure(
        failureKind: AppLlmFailureKind.unsupportedPlatform,
        detail: _detail,
      );

  @override
  Stream<String> chatStream(AppLlmChatRequest request) => Stream.error(
    const AppLlmStreamException(
      failureKind: AppLlmFailureKind.unsupportedPlatform,
      detail: _detail,
    ),
  );

  @override
  Future<void> shutdownPhysicalDispatches() async {}
}

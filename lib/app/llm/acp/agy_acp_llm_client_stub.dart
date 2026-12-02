import '../app_llm_client_contract.dart';
import '../app_llm_client_types.dart';
import 'agy_acp_process_manager.dart';

final class AgyAcpLlmClient
    implements AppLlmClient, AppLlmPhysicalDispatchLifecycle {
  const AgyAcpLlmClient({String? customPath});

  const AgyAcpLlmClient.withProcessManager(
    AgyAcpProcessManager processManager, {
    String? customPath,
  });

  AgyAcpLlmClient forPath(String path) => this;

  Future<void> shutdownPath(String path) async {}

  static const _detail = 'AGY ACP 本地连接仅支持桌面系统。';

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

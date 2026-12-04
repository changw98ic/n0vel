import '../llm/acp/acp_agent.dart';
import '../llm/acp/acp_process_manager.dart';
import '../llm/app_llm_client_contract.dart';

/// Shares each agent's local process between connection checks and writing.
final class AcpProcessManagers implements AppLlmPhysicalDispatchLifecycle {
  final _managers = <AcpAgent, AcpProcessManager>{};

  AcpProcessManager operator [](AcpAgent agent) =>
      _managers.putIfAbsent(agent, () => AcpProcessManager(agent: agent));

  @override
  Future<void> shutdownPhysicalDispatches() async {
    await Future.wait(_managers.values.map((manager) => manager.shutdown()));
  }
}

import 'acp_agent.dart';
import 'acp_probe_manager.dart';

final class AcpProcessManager {
  AcpProcessManager({this.agent = AcpAgent.agy, String? customPath});

  final AcpAgent agent;

  Future<AcpProbeResult> probeConnection({String? customPath}) async =>
      const AcpProbeResult(available: false, detail: 'ACP 本地连接仅支持桌面系统。');

  Future<void> shutdown() async {}

  Future<void> shutdownPath(String path) async {}
}

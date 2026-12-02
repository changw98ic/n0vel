import 'agy_acp_probe_manager.dart';

final class AgyAcpProcessManager {
  AgyAcpProcessManager({String? customPath});

  Future<AgyAcpProbeResult> probeConnection({String? customPath}) async =>
      const AgyAcpProbeResult(available: false, detail: 'AGY ACP 本地连接仅支持桌面系统。');

  Future<void> shutdown() async {}

  Future<void> shutdownPath(String path) async {}
}

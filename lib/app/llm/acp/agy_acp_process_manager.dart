import 'dart:async';
import 'dart:io';

import '../app_llm_client_types.dart';
import 'acp_json_rpc_codec.dart';
import 'agy_acp_protocol_client.dart';

typedef AgyAcpProcessStarter =
    Future<Process> Function(
      String executable,
      List<String> arguments, {
      String? workingDirectory,
    });

const agyAcpShutdownGrace = Duration(seconds: 3);
const _idleTimeout = Duration(minutes: 10);
const _installGuidance = '找不到 AGY CLI。请安装 agy，并将其加入 PATH 或选择可执行文件。';

final class AgyAcpProbeResult {
  const AgyAcpProbeResult({
    required this.available,
    this.executablePath,
    this.authenticated,
    this.models = const [],
    this.detail,
  });

  final bool available;
  final String? executablePath;
  final bool? authenticated;
  final List<String> models;
  final String? detail;
}

final class AgyAcpProcessManager {
  AgyAcpProcessManager({
    String? customPath,
    AgyAcpProcessStarter processStarter = Process.start,
  }) : _customPath = customPath,
       _processStarter = processStarter;

  final String? _customPath;
  final AgyAcpProcessStarter _processStarter;
  final _connections = <String, Future<AgyAcpConnection>>{};
  Future<void>? _shutdown;

  Future<String?> resolveAgyExecutable({String? customPath}) async {
    final path = customPath ?? _customPath;
    if (path != null && path.isNotEmpty) {
      final file = File(path).absolute;
      return await _isExecutable(file.path) ? file.path : null;
    }

    final searchPath = Platform.environment['PATH'];
    if (searchPath == null) return null;
    final names = Platform.isWindows ? ['agy.exe', 'agy'] : ['agy'];
    for (final entry in searchPath.split(Platform.isWindows ? ';' : ':')) {
      final directory = entry.isEmpty ? Directory.current : Directory(entry);
      for (final name in names) {
        final candidate =
            '${directory.absolute.path}${Platform.pathSeparator}$name';
        if (await _isExecutable(candidate)) return candidate;
      }
    }
    return null;
  }

  Future<bool> _isExecutable(String path) async {
    final stat = await FileStat.stat(path);
    return stat.type == FileSystemEntityType.file &&
        (Platform.isWindows || (stat.mode & 0x49) != 0);
  }

  Future<T> withConnection<T>(
    Future<T> Function(AgyAcpConnection connection) action, {
    String? customPath,
  }) async {
    final pending = _shutdown;
    if (pending != null) {
      throw const AcpTransportFailure('AGY ACP 正在关闭');
    }

    final path = customPath ?? _customPath ?? '';
    final opening = _connections.putIfAbsent(path, () => _open(path));
    final connection = await opening;
    if (_shutdown != null || connection._closing != null) {
      throw const AcpTransportFailure('AGY ACP 连接正在关闭');
    }

    connection._idleTimer?.cancel();
    connection._active++;
    try {
      return await action(connection);
    } finally {
      connection._active--;
      if (connection._active == 0 && connection._closing == null) {
        connection._idleTimer = Timer(_idleTimeout, () {
          unawaited(connection.close());
        });
      }
    }
  }

  Future<AgyAcpConnection> _open(String path) async {
    Directory? directory;
    AgyAcpConnection? connection;
    try {
      final executable = await resolveAgyExecutable(customPath: path);
      if (executable == null) throw const AcpTransportFailure(_installGuidance);

      directory = await Directory.systemTemp.createTemp('n0vel-agy-acp-');
      final process = await _processStarter(executable, const [
        'acp',
        '--stdio',
        '--sandbox',
        '--disable-telemetry',
      ], workingDirectory: directory.path);
      final started = AgyAcpConnection._(
        process,
        directory,
        () => _connections.remove(path),
      );
      connection = started;
      unawaited(started.protocol.disconnected.then((_) => started.close()));
      return started;
    } finally {
      if (connection == null) {
        _connections.remove(path);
        if (directory != null) await directory.delete(recursive: true);
      }
    }
  }

  Future<AgyAcpProbeResult> probeConnection({String? customPath}) async {
    String? executable;
    try {
      final found = await resolveAgyExecutable(customPath: customPath);
      executable = found;
      if (found == null) {
        return const AgyAcpProbeResult(
          available: false,
          detail: _installGuidance,
        );
      }
      return await withConnection((connection) {
        return _probe(connection, found).timeout(
          Duration(milliseconds: AppLlmTimeoutConfig.defaults.connectTimeoutMs),
          onTimeout: () async {
            await connection.close();
            throw TimeoutException('AGY ACP 连接检测超时');
          },
        );
      }, customPath: customPath);
    } on AcpRpcError catch (error) {
      if (error.requiresLogin) {
        return AgyAcpProbeResult(
          available: true,
          executablePath: executable,
          authenticated: false,
          detail: agyAcpLoginGuidance,
        );
      }
      return _probeFailure(executable, error.toString());
    } on AcpInvalidResponse catch (error) {
      return _probeFailure(executable, error.detail);
    } on AcpTransportFailure catch (error) {
      return _probeFailure(executable, error.detail);
    } on IOException catch (error) {
      return _probeFailure(executable, error.toString());
    } on TimeoutException catch (error) {
      return _probeFailure(executable, error.message);
    }
  }

  Future<AgyAcpProbeResult> _probe(
    AgyAcpConnection connection,
    String executable,
  ) async {
    final initialized = await connection.protocol.initialize();
    final authenticated = acpAuthenticationStatus(initialized);
    final advertisedModels = _modelIds(initialized);
    if (authenticated == false) {
      await connection.close();
      return AgyAcpProbeResult(
        available: true,
        executablePath: executable,
        authenticated: false,
        models: advertisedModels ?? const [],
        detail: agyAcpLoginGuidance,
      );
    }
    final models = authenticated == true && advertisedModels != null
        ? advertisedModels
        : _modelIds(await connection.protocol.newSession(connection.cwd)) ??
              advertisedModels;
    return AgyAcpProbeResult(
      available: true,
      executablePath: executable,
      authenticated: true,
      models: models ?? const [],
    );
  }

  static List<String>? _modelIds(AcpJsonObject reply) {
    final models = reply['models'];
    if (models == null) return null;
    final available = switch (models) {
      {'availableModels': final List<Object?> entries} => entries,
      final List<Object?> entries => entries,
      _ => throw const AcpInvalidResponse('AGY ACP 返回了无效的模型列表'),
    };
    return List.unmodifiable(
      available.map(
        (entry) => switch (entry) {
          {'modelId': final String id} => id,
          final String id => id,
          _ => throw const AcpInvalidResponse('AGY ACP 模型缺少标识'),
        },
      ),
    );
  }

  AgyAcpProbeResult _probeFailure(String? executable, String? detail) =>
      AgyAcpProbeResult(
        available: executable != null,
        executablePath: executable,
        detail: detail,
      );

  Future<void> shutdown() =>
      _shutdown ??= _closeConnections().whenComplete(() => _shutdown = null);

  Future<void> _closeConnections() async {
    final openings = _connections.values.toList();
    await Future.wait(
      openings.map((opening) async {
        await (await opening).close();
      }),
    );
  }
}

final class AgyAcpConnection {
  AgyAcpConnection._(this._process, this._directory, this._onClosed)
    : protocol = AgyAcpProtocolClient(_process);

  final Process _process;
  final Directory _directory;
  final void Function() _onClosed;
  final AgyAcpProtocolClient protocol;
  Timer? _idleTimer;
  Future<void>? _closing;
  int _active = 0;

  String get cwd => _directory.path;

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _idleTimer?.cancel();
    try {
      _process.kill(ProcessSignal.sigterm);
      await _process.exitCode.timeout(
        agyAcpShutdownGrace,
        onTimeout: () {
          _process.kill(ProcessSignal.sigkill);
          return _process.exitCode;
        },
      );
    } finally {
      try {
        await protocol.close();
      } finally {
        try {
          await _directory.delete(recursive: true);
        } finally {
          _onClosed();
        }
      }
    }
  }
}

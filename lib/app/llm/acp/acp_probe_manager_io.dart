import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import '../app_llm_client_types.dart';
import 'acp_agent.dart';
import 'acp_json_rpc_codec.dart';
import 'acp_probe_manager.dart';
import 'acp_protocol_client.dart';

typedef AcpProcessStarter =
    Future<Process> Function(
      String executable,
      List<String> arguments, {
      String? workingDirectory,
      Map<String, String>? environment,
    });

const acpShutdownGrace = Duration(seconds: 3);
const _idleTimeout = Duration(minutes: 10);

final class AcpProcessManager {
  AcpProcessManager({
    this.agent = AcpAgent.agy,
    String? customPath,
    AcpProcessStarter processStarter = Process.start,
  }) : _customPath = customPath,
       _processStarter = processStarter;

  final AcpAgent agent;
  final String? _customPath;
  final AcpProcessStarter _processStarter;
  final _connections = <String, Future<AcpConnection>>{};
  final _closingConnections = <AcpConnection, String>{};
  Future<void>? _shutdown;
  int _shutdownRevision = 0;

  String _pathFor(String? customPath) {
    final path = customPath?.trim();
    return path == null || path.isEmpty ? _customPath?.trim() ?? '' : path;
  }

  Future<List<String>> _searchDirectories() async {
    final env = Platform.environment;
    final separator = Platform.isWindows ? ';' : ':';
    final inherited = env['PATH']?.split(separator) ?? const <String>[];
    if (Platform.isWindows) {
      return [...inherited, if (env['APPDATA'] case final data?) '$data\\npm'];
    }
    final home = env['HOME'];
    final directories = <String>[
      ...inherited,
      if (home != null) ...['$home/.local/bin', '$home/.opencode/bin'],
      if (Platform.isMacOS) '/opt/homebrew/bin',
      '/usr/local/bin',
    ];
    if (home != null) {
      final root = env['NVM_DIR'] ?? '$home/.nvm';
      final versions = Directory('$root/versions/node');
      if (await versions.exists()) {
        final alias = File('$root/alias/default');
        if (await alias.exists()) {
          final version = (await alias.readAsString()).trim();
          if (RegExp(r'^v?\d+\.\d+\.\d+$').hasMatch(version)) {
            directories.add(
              '${versions.path}/v${version.replaceFirst('v', '')}/bin',
            );
          }
        }
        await for (final dir in versions.list()) {
          if (dir is Directory) directories.add('${dir.path}/bin');
        }
      }
    }
    return directories.toSet().toList();
  }

  Future<String?> resolveExecutable({String? customPath}) async {
    final path = _pathFor(customPath);
    if (path.isNotEmpty) {
      final file = File(path).absolute;
      return await _isExecutable(file.path) ? file.path : null;
    }

    final names = Platform.isWindows
        ? [
            '${agent.executable}.exe',
            '${agent.executable}.cmd',
            '${agent.executable}.bat',
            agent.executable,
          ]
        : [agent.executable];
    for (final entry in await _searchDirectories()) {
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
    Future<T> Function(AcpConnection connection) action, {
    String? customPath,
  }) async {
    if (_shutdown != null) {
      throw const AcpTransportFailure('ACP 正在关闭');
    }
    final revision = _shutdownRevision;

    final path = _pathFor(customPath);
    final opening = _connections.putIfAbsent(path, () {
      late final Future<AcpConnection> opening;
      opening = _open(path, () {
        if (identical(_connections[path], opening)) _connections.remove(path);
      });
      return opening;
    });
    final connection = await opening;
    connection._idleTimer?.cancel();
    final previous = connection._pendingTurn;
    final turn = Completer<void>();
    connection._pendingTurn = turn.future;
    try {
      await previous;
      if (revision != _shutdownRevision) {
        throw const AcpTransportFailure('ACP 正在关闭');
      }
      if (connection._closing != null ||
          !identical(_connections[path], opening)) {
        if (previous == null) {
          throw const AcpTransportFailure('ACP 连接正在关闭');
        }
        return withConnection(action, customPath: path);
      }
      return await action(connection);
    } finally {
      turn.complete();
      if (identical(connection._pendingTurn, turn.future)) {
        connection._pendingTurn = null;
        if (connection._closing == null) {
          connection._idleTimer = Timer(_idleTimeout, () {
            unawaited(connection.close());
          });
        }
      }
    }
  }

  Future<AcpConnection> _open(String path, void Function() detach) async {
    Directory? directory;
    AcpConnection? connection;
    try {
      final executable = await resolveExecutable(customPath: path);
      if (executable == null) throw AcpTransportFailure(agent.installGuidance);

      directory = await Directory.systemTemp.createTemp(
        'n0vel-${agent.name}-acp-',
      );
      final process = await _processStarter(
        executable,
        agent.arguments,
        workingDirectory: directory.path,
        environment: {
          'PATH': {
            File(executable).parent.path,
            ...await _searchDirectories(),
          }.join(Platform.isWindows ? ';' : ':'),
        },
      );
      late final AcpConnection started;
      started = AcpConnection._(process, directory, agent, () {
        detach();
        _closingConnections[started] = path;
      }, () => _closingConnections.remove(started));
      connection = started;
      unawaited(started.protocol.disconnected.then((_) => started.close()));
      return started;
    } finally {
      if (connection == null) {
        detach();
        if (directory != null) await directory.delete(recursive: true);
      }
    }
  }

  Future<AcpProbeResult> probeConnection({String? customPath}) async {
    String? executable;
    try {
      final found = await resolveExecutable(customPath: customPath);
      executable = found;
      if (found == null) {
        return AcpProbeResult(available: false, detail: agent.installGuidance);
      }
      return await withConnection((connection) {
        return _probe(connection, found).timeout(
          Duration(milliseconds: AppLlmTimeoutConfig.defaults.connectTimeoutMs),
          onTimeout: () async {
            await connection.close();
            throw TimeoutException('ACP 连接检测超时');
          },
        );
      }, customPath: customPath);
    } on AcpRpcError catch (error) {
      if (error.requiresLogin) {
        return AcpProbeResult(
          available: true,
          executablePath: executable,
          authenticated: false,
          detail: agent.loginGuidance,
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

  Future<AcpProbeResult> _probe(
    AcpConnection connection,
    String executable,
  ) async {
    final initialized = await connection.protocol.initialize();
    final authenticated = acpAuthenticationStatus(initialized);
    final advertisedModels = _modelIds(initialized);
    if (authenticated == false) {
      await connection.close();
      return AcpProbeResult(
        available: true,
        executablePath: executable,
        authenticated: false,
        models: advertisedModels ?? const [],
        detail: agent.loginGuidance,
      );
    }
    final models = authenticated == true && advertisedModels != null
        ? advertisedModels
        : _modelIds(await connection.protocol.newSession(connection.cwd)) ??
              advertisedModels;
    return AcpProbeResult(
      available: true,
      executablePath: executable,
      authenticated: true,
      models: models ?? const [],
    );
  }

  static List<String>? _modelIds(AcpJsonObject reply) {
    final config = acpModelConfig(reply);
    if (config != null) return config.models;
    final models = reply['models'];
    if (models == null) return null;
    final available = switch (models) {
      {'availableModels': final List<Object?> entries} => entries,
      final List<Object?> entries => entries,
      _ => throw const AcpInvalidResponse('ACP 返回了无效的模型列表'),
    };
    return List.unmodifiable(
      available.map(
        (entry) => switch (entry) {
          {'modelId': final String id} => id,
          final String id => id,
          _ => throw const AcpInvalidResponse('ACP 模型缺少标识'),
        },
      ),
    );
  }

  AcpProbeResult _probeFailure(String? executable, String? detail) =>
      AcpProbeResult(
        available: executable != null,
        executablePath: executable,
        detail: detail,
      );

  Future<void> shutdown() => _shutdown ??= _shutdownAll();

  Future<void> _shutdownAll() {
    _shutdownRevision++;
    return _closeConnections(
      _connections.values.toList(),
      _closingConnections.keys.toList(),
    ).whenComplete(() => _shutdown = null);
  }

  Future<void> shutdownPath(String path) {
    final key = _pathFor(path);
    final opening = _connections[key];
    return _closeConnections(
      [?opening],
      [
        for (final entry in _closingConnections.entries)
          if (entry.value == key) entry.key,
      ],
    );
  }

  Future<void> _closeConnections(
    Iterable<Future<AcpConnection>> openings,
    Iterable<AcpConnection> closing,
  ) async {
    await Future.wait([
      for (final connection in closing) connection.close(),
      for (final opening in openings)
        () async {
          final AcpConnection connection;
          try {
            connection = await opening;
          } catch (_) {
            return;
          }
          await connection.close();
        }(),
    ]);
  }
}

final class AcpConnection {
  AcpConnection._(
    this._process,
    this._directory,
    AcpAgent agent,
    this._onClosing,
    this._onClosed,
  ) : protocol = AcpProtocolClient(_process, agent);

  final Process _process;
  final Directory _directory;
  final void Function() _onClosing;
  final void Function() _onClosed;
  final AcpProtocolClient protocol;
  Timer? _idleTimer;
  Future<void>? _closing;
  Future<void>? _pendingTurn;

  String get cwd => _directory.path;

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _onClosing();
    _idleTimer?.cancel();
    try {
      _process.kill(ProcessSignal.sigterm);
      await _process.exitCode.timeout(
        acpShutdownGrace,
        onTimeout: () {
          _process.kill(ProcessSignal.sigkill);
          return _process.exitCode;
        },
      );
    } catch (error, stackTrace) {
      developer.log('关闭 ACP 进程失败', error: error, stackTrace: stackTrace);
    } finally {
      try {
        await protocol.close();
      } catch (error, stackTrace) {
        developer.log('关闭 ACP 连接失败', error: error, stackTrace: stackTrace);
      } finally {
        try {
          await _directory.delete(recursive: true);
        } on FileSystemException catch (error, stackTrace) {
          developer.log('清理 ACP 临时目录失败', error: error, stackTrace: stackTrace);
        } finally {
          _onClosed();
        }
      }
    }
  }
}

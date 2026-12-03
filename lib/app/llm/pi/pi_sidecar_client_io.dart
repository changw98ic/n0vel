import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'pi_sidecar_client.dart';

class _PendingRequest {
  _PendingRequest(this.completer, this.onDelta);

  final Completer<Map<String, Object?>> completer;
  final void Function(String delta)? onDelta;
}

class IoPiSidecarClient implements PiSidecarClient {
  IoPiSidecarClient({this.executableOverride, this.argumentsOverride});

  final String? executableOverride;
  final List<String>? argumentsOverride;

  Process? _process;
  StreamSubscription<String>? _stdoutSub;
  StreamSubscription<String>? _stderrSub;
  final Map<String, _PendingRequest> _pending = {};
  int _nextId = 0;
  bool _disposed = false;

  (String, List<String>)? _resolveLaunchCommand() {
    if (executableOverride != null && executableOverride!.isNotEmpty) {
      return (executableOverride!, argumentsOverride ?? const []);
    }
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final binaryName = Platform.isWindows
        ? 'n0vel-pi-sidecar.exe'
        : 'n0vel-pi-sidecar';
    final candidates = <String>[
      '$exeDir${Platform.pathSeparator}$binaryName',
      '$exeDir${Platform.pathSeparator}lib${Platform.pathSeparator}$binaryName',
      '$exeDir${Platform.pathSeparator}..${Platform.pathSeparator}Resources${Platform.pathSeparator}$binaryName',
      '${Directory.current.path}${Platform.pathSeparator}sidecar${Platform.pathSeparator}pi-agent${Platform.pathSeparator}dist${Platform.pathSeparator}$binaryName',
    ];
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) {
        return (candidate, const <String>[]);
      }
    }
    final devEntry = File(
      '${Directory.current.path}${Platform.pathSeparator}sidecar${Platform.pathSeparator}pi-agent${Platform.pathSeparator}src${Platform.pathSeparator}main.ts',
    );
    if (devEntry.existsSync()) {
      return ('bun', ['run', devEntry.path]);
    }
    return null;
  }

  @override
  bool get isSupported => !_disposed && _resolveLaunchCommand() != null;

  Future<Process> _ensureStarted() async {
    if (_disposed) {
      throw StateError('PiSidecarClient has been disposed.');
    }
    final existing = _process;
    if (existing != null) return existing;

    final command = _resolveLaunchCommand();
    if (command == null) {
      throw StateError('未找到内置 Pi Sidecar 可执行文件。');
    }
    final process = await Process.start(
      command.$1,
      command.$2,
      runInShell: false,
    );
    _process = process;
    _stdoutSub = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_handleLine);
    _stderrSub = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((_) {});
    unawaited(
      process.exitCode.then((code) {
        if (identical(_process, process)) {
          _process = null;
          _failAllPending(StateError('Pi Sidecar 进程意外退出（exitCode=$code）。'));
        }
      }),
    );
    return process;
  }

  void _handleLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return;
    }
    if (decoded is! Map<String, Object?>) return;
    final id = decoded['id']?.toString() ?? '';
    final pending = _pending[id];
    if (pending == null) return;

    if (decoded['event'] == 'delta') {
      final delta = decoded['text']?.toString() ?? '';
      if (delta.isNotEmpty) {
        pending.onDelta?.call(delta);
      }
      return;
    }

    _pending.remove(id);
    if (decoded['ok'] == true) {
      final result = decoded['result'];
      pending.completer.complete(
        result is Map<String, Object?> ? result : const <String, Object?>{},
      );
    } else {
      pending.completer.completeError(
        StateError(decoded['error']?.toString() ?? 'Pi Sidecar 请求失败'),
      );
    }
  }

  void _failAllPending(Object error) {
    final entries = List<_PendingRequest>.from(_pending.values);
    _pending.clear();
    for (final entry in entries) {
      if (!entry.completer.isCompleted) {
        entry.completer.completeError(error);
      }
    }
  }

  Future<Map<String, Object?>> _call(
    String method,
    Map<String, Object?> params, {
    void Function(String delta)? onDelta,
    Duration timeout = const Duration(seconds: 90),
  }) async {
    final process = await _ensureStarted();
    final id = 'pi-${++_nextId}';
    final completer = Completer<Map<String, Object?>>();
    _pending[id] = _PendingRequest(completer, onDelta);
    process.stdin.writeln(
      jsonEncode(<String, Object?>{'id': id, 'method': method, 'params': params}),
    );
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw TimeoutException('Pi Sidecar 响应超时（${timeout.inSeconds}s）');
      },
    );
  }

  @override
  Future<PiSidecarHealth> health({String? projectId}) async {
    if (!isSupported) {
      return const PiSidecarHealth(available: false, error: '未检测到 Pi Sidecar');
    }
    try {
      final res = await _call(
        'health',
        {'projectId': ?projectId},
        timeout: const Duration(seconds: 15),
      );
      final rawSkills = res['skills'];
      final skills = <PiSidecarSkillSummary>[
        if (rawSkills is List)
          for (final item in rawSkills)
            if (item is Map)
              PiSidecarSkillSummary(
                name: item['name']?.toString() ?? '',
                label: item['label']?.toString() ?? '',
              ),
      ];
      final rawRules = res['learnedRules'];
      final rules = <String>[
        if (rawRules is List) ...rawRules.map((e) => e.toString()),
      ];
      final rawModels = res['availableModels'];
      final models = <String>[
        if (rawModels is List) ...rawModels.map((e) => e.toString()),
      ];
      return PiSidecarHealth(
        available: true,
        engine: res['engine']?.toString() ?? 'pi-sdk',
        skills: skills,
        learnedRules: rules,
        availableModels: models,
      );
    } catch (error) {
      return PiSidecarHealth(available: false, error: error.toString());
    }
  }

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
  }) async {
    final res = await _call(
      'chat',
      {
        'sessionKey': sessionKey,
        'message': message,
        'storyContext': storyContext,
        'draftExcerpt': draftExcerpt,
        'openMarkCount': openMarkCount,
        'projectId': ?projectId,
        'learnedRules': learnedRules,
        ...providerConfig.toJson(),
      },
      onDelta: onDelta,
    );
    return res['text']?.toString().trim() ?? '';
  }

  @override
  Future<List<String>> runLearningLoop({
    required String projectId,
    required List<PiLearningSample> samples,
    required List<String> existingRules,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  }) async {
    final res = await _call('learn_loop', {
      'projectId': projectId,
      'samples': [for (final s in samples) s.toJson()],
      'existingRules': existingRules,
      ...providerConfig.toJson(),
    });
    final raw = res['rules'];
    if (raw is List) {
      return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    }
    return existingRules;
  }

  @override
  Future<void> resetSession(String sessionKey) async {
    if (_process == null) return;
    await _call(
      'reset_session',
      {'sessionKey': sessionKey},
      timeout: const Duration(seconds: 10),
    );
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _stdoutSub?.cancel();
    await _stderrSub?.cancel();
    final process = _process;
    _process = null;
    if (process != null) {
      try {
        await process.stdin.close();
      } catch (_) {}
      process.kill();
    }
    _failAllPending(StateError('PiSidecarClient disposed.'));
  }
}

PiSidecarClient createPlatformPiSidecarClient() => IoPiSidecarClient();

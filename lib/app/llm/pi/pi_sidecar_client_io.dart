import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../logging/app_log.dart';
import 'pi_sidecar_client.dart';

class _PendingRequest {
  _PendingRequest(this.process, this.completer, this.onDelta, this.onStatus);

  final Process process;
  final Completer<Map<String, Object?>> completer;
  final void Function(String delta)? onDelta;
  final void Function(String status)? onStatus;
  Timer? timeoutTimer;
  void Function()? onProgress;

  void cancelTimeout() {
    timeoutTimer?.cancel();
    timeoutTimer = null;
  }
}

class IoPiSidecarClient implements PiSidecarClient {
  IoPiSidecarClient({
    this.executableOverride,
    this.argumentsOverride,
    this.chatTimeout = const Duration(seconds: 90),
  });

  final String? executableOverride;
  final List<String>? argumentsOverride;
  final Duration chatTimeout;

  Process? _process;
  Future<Process>? _startingProcess;
  StreamSubscription<String>? _stdoutSub;
  StreamSubscription<String>? _stderrSub;
  final Map<String, _PendingRequest> _pending = {};
  final List<String> _recentStderr = [];
  int _nextId = 0;
  bool _disposed = false;

  static const int _maxStderrLines = 20;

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

  Future<Process> _ensureStarted() {
    if (_disposed) {
      throw StateError('PiSidecarClient has been disposed.');
    }
    final existing = _process;
    if (existing != null) return Future.value(existing);
    final inflight = _startingProcess;
    if (inflight != null) return inflight;

    final startFuture = _startProcess();
    _startingProcess = startFuture;
    return startFuture.whenComplete(() {
      if (identical(_startingProcess, startFuture)) {
        _startingProcess = null;
      }
    });
  }

  Future<Process> _startProcess() async {
    final command = _resolveLaunchCommand();
    if (command == null) {
      throw StateError('未找到内置 Pi Sidecar 可执行文件。');
    }
    final process = await Process.start(
      command.$1,
      command.$2,
      runInShell: false,
    );
    if (_disposed) {
      process.kill();
      throw StateError('PiSidecarClient disposed during startup.');
    }
    _process = process;
    _recentStderr.clear();
    _stdoutSub = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_handleLine);
    _stderrSub = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_handleStderrLine);
    unawaited(
      process.exitCode.then((code) {
        if (identical(_process, process)) {
          _process = null;
        }
        final stderrSummary = _recentStderr.isEmpty
            ? ''
            : ' stderr: ${_recentStderr.join(' | ')}';
        _failPendingForProcess(
          process,
          StateError('Pi Sidecar 进程意外退出（exitCode=$code）。$stderrSummary'),
        );
      }),
    );
    return process;
  }

  void _handleStderrLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    if (_recentStderr.length >= _maxStderrLines) {
      _recentStderr.removeAt(0);
    }
    _recentStderr.add(trimmed);
    AppLog.w('stderr: $trimmed', tag: 'PiSidecar');
  }

  void _handleLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (error) {
      AppLog.w('忽略无法解析的 stdout 行（$error）：$trimmed', tag: 'PiSidecar');
      return;
    }
    if (decoded is! Map<String, Object?>) {
      AppLog.w('忽略非对象 stdout 协议帧：$trimmed', tag: 'PiSidecar');
      return;
    }
    final id = decoded['id']?.toString() ?? '';
    final pending = _pending[id];
    if (pending == null) {
      AppLog.w('收到未匹配请求 id="$id" 的协议帧', tag: 'PiSidecar');
      return;
    }

    if (decoded['event'] == 'delta') {
      final delta = decoded['text']?.toString() ?? '';
      if (delta.isNotEmpty) {
        pending.onProgress?.call();
        pending.onDelta?.call(delta);
      }
      return;
    }
    if (decoded['event'] == 'status') {
      final label = decoded['label']?.toString() ?? '';
      if (label.isNotEmpty) {
        pending.onProgress?.call();
        pending.onStatus?.call(label);
      }
      return;
    }

    _pending.remove(id);
    pending.cancelTimeout();
    if (decoded['ok'] == true) {
      final result = decoded['result'];
      if (result is Map<String, Object?>) {
        pending.completer.complete(result);
      } else {
        pending.completer.completeError(
          FormatException('Pi Sidecar 协议错误：ok=true 但缺少有效的 result 对象（id=$id）。'),
        );
      }
    } else {
      pending.completer.completeError(
        StateError(decoded['error']?.toString() ?? 'Pi Sidecar 请求失败'),
      );
    }
  }

  void _failPendingForProcess(Process process, Object error) {
    final ids = [
      for (final entry in _pending.entries)
        if (identical(entry.value.process, process)) entry.key,
    ];
    for (final id in ids) {
      final entry = _pending.remove(id)!;
      entry.cancelTimeout();
      if (!entry.completer.isCompleted) {
        entry.completer.completeError(error);
      }
    }
  }

  void _failAllPending(Object error) {
    final entries = List<_PendingRequest>.from(_pending.values);
    _pending.clear();
    for (final entry in entries) {
      entry.cancelTimeout();
      if (!entry.completer.isCompleted) {
        entry.completer.completeError(error);
      }
    }
  }

  ({String id, Future<Map<String, Object?>> result, _PendingRequest pending})
  _sendRequest(
    Process process,
    String method,
    Map<String, Object?> params, {
    void Function(String delta)? onDelta,
    void Function(String status)? onStatus,
  }) {
    final id = 'pi-${++_nextId}';
    final completer = Completer<Map<String, Object?>>();
    final pending = _PendingRequest(process, completer, onDelta, onStatus);
    _pending[id] = pending;
    process.stdin.writeln(
      jsonEncode(<String, Object?>{
        'id': id,
        'method': method,
        'params': params,
      }),
    );
    return (id: id, result: completer.future, pending: pending);
  }

  void _cancelTimedOutChat(
    Process process,
    String sessionKey,
    String requestId,
  ) {
    final cancel = _sendRequest(process, 'cancel_chat', {
      'sessionKey': sessionKey,
      'requestId': requestId,
    });
    final cancelTimeout = chatTimeout < const Duration(seconds: 10)
        ? chatTimeout
        : const Duration(seconds: 10);
    unawaited(
      cancel.result
          .timeout(
            cancelTimeout,
            onTimeout: () {
              _pending.remove(cancel.id);
              throw TimeoutException(
                'Pi Sidecar 取消响应超时（${cancelTimeout.inMilliseconds}ms）',
              );
            },
          )
          .then<void>(
            (_) {},
            onError: (Object error) {
              AppLog.w('取消超时对话失败：$error', tag: 'PiSidecar');
            },
          ),
    );
  }

  Future<Map<String, Object?>> _call(
    String method,
    Map<String, Object?> params, {
    void Function(String delta)? onDelta,
    void Function(String status)? onStatus,
    Duration timeout = const Duration(seconds: 90),
  }) async {
    final process = await _ensureStarted();
    final request = _sendRequest(
      process,
      method,
      params,
      onDelta: onDelta,
      onStatus: onStatus,
    );
    final timeoutLabel =
        timeout.inMilliseconds >= 1000 && timeout.inMilliseconds % 1000 == 0
        ? '${timeout.inSeconds}s'
        : '${timeout.inMilliseconds}ms';
    if (method == 'chat') {
      final sessionKey = params['sessionKey'] as String;
      void armTimeout() {
        request.pending.cancelTimeout();
        request.pending.timeoutTimer = Timer(timeout, () {
          if (!identical(_pending[request.id], request.pending)) return;
          request.pending.timeoutTimer = null;
          _pending.remove(request.id);
          _cancelTimedOutChat(process, sessionKey, request.id);
          if (!request.pending.completer.isCompleted) {
            request.pending.completer.completeError(
              TimeoutException('Pi Sidecar 响应超时（$timeoutLabel）'),
            );
          }
        });
      }

      request.pending.onProgress = armTimeout;
      armTimeout();
      return request.result;
    }
    return request.result.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(request.id);
        throw TimeoutException('Pi Sidecar 响应超时（$timeoutLabel）');
      },
    );
  }

  @override
  Future<PiSidecarHealth> health({String? projectId}) async {
    if (!isSupported) {
      return const PiSidecarHealth(available: false, error: '未检测到 Pi Sidecar');
    }
    try {
      final res = await _call('health', {
        'projectId': ?projectId,
      }, timeout: const Duration(seconds: 15));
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
        pid: res['pid'] is int ? res['pid'] as int : null,
        skills: skills,
        learnedRules: rules,
        availableModels: models,
      );
    } catch (error) {
      return PiSidecarHealth(available: false, error: error.toString());
    }
  }

  @override
  Future<List<String>> getRules(String projectId) async {
    final res = await _call('rules_get', {
      'projectId': projectId,
    }, timeout: const Duration(seconds: 15));
    final raw = res['rules'];
    if (raw is! List) {
      throw StateError('Pi Sidecar rules_get 返回格式无效。');
    }
    return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
  }

  @override
  Future<List<String>> setRules(String projectId, List<String> rules) async {
    final res = await _call('rules_set', {
      'projectId': projectId,
      'rules': rules,
    }, timeout: const Duration(seconds: 15));
    final raw = res['rules'];
    if (raw is! List) {
      throw StateError('Pi Sidecar rules_set 返回格式无效。');
    }
    return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
  }

  @override
  Future<String> chat({
    required String sessionKey,
    required String message,
    required String storyContext,
    required String draftExcerpt,
    required int openMarkCount,
    String? projectId,
    List<String>? learnedRules,
    bool enableWebSearch = false,
    PiProviderConfig providerConfig = const PiProviderConfig(),
    void Function(String delta)? onDelta,
    void Function(String status)? onStatus,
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
        'learnedRules': ?learnedRules,
        'enableWebSearch': enableWebSearch,
        ...providerConfig.toJson(),
      },
      onDelta: onDelta,
      onStatus: onStatus,
      timeout: chatTimeout,
    );
    return res['text']?.toString().trim() ?? '';
  }

  @override
  Future<PiCoCreateWorkPlan> coCreateWork({
    required String title,
    String genre = '',
    String premise = '',
    String feedback = '',
    PiCoCreateWorkPlan? previousPlan,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  }) async {
    final res = await _call('co_create_work', {
      'title': title,
      'genre': genre,
      'premise': premise,
      'feedback': feedback,
      if (previousPlan != null) 'previousPlan': previousPlan.toJson(),
      ...providerConfig.toJson(),
    });
    final scenes = <({String chapterLabel, String title, String summary})>[];
    if (res['scenes'] is List) {
      for (final item in res['scenes'] as List) {
        if (item is Map) {
          scenes.add((
            chapterLabel: item['chapterLabel']?.toString() ?? '第 1 章',
            title: item['title']?.toString() ?? '未命名章节',
            summary: item['summary']?.toString() ?? '',
          ));
        }
      }
    }
    final characters = <({String name, String role, String summary})>[];
    if (res['characters'] is List) {
      for (final item in res['characters'] as List) {
        if (item is Map) {
          characters.add((
            name: item['name']?.toString() ?? '未命名角色',
            role: item['role']?.toString() ?? '',
            summary: item['summary']?.toString() ?? '',
          ));
        }
      }
    }
    final worldNodes = <({String title, String type, String summary})>[];
    if (res['worldNodes'] is List) {
      for (final item in res['worldNodes'] as List) {
        if (item is Map) {
          worldNodes.add((
            title: item['title']?.toString() ?? '未命名设定',
            type: item['type']?.toString() ?? '设定',
            summary: item['summary']?.toString() ?? '',
          ));
        }
      }
    }
    return PiCoCreateWorkPlan(
      summary: res['summary']?.toString() ?? '',
      scenes: scenes,
      characters: characters,
      worldNodes: worldNodes,
    );
  }

  @override
  Future<Map<String, String>> batchRevise({
    required String projectId,
    required String draftText,
    required List<PiBatchRevisionMark> marks,
    required String storyContext,
    List<String>? learnedRules,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  }) async {
    final res = await _call('batch_revise', {
      'projectId': projectId,
      'draftText': draftText,
      'marks': [for (final m in marks) m.toJson()],
      'storyContext': storyContext,
      'learnedRules': ?learnedRules,
      ...providerConfig.toJson(),
    });
    final raw = res['revisions'];
    if (raw is! List) {
      throw StateError('Pi Sidecar batch_revise 返回缺少 revisions 数组。');
    }
    final result = <String, String>{};
    for (final item in raw) {
      if (item is Map) {
        final id = item['id']?.toString() ?? '';
        final replacement = item['replacement']?.toString() ?? '';
        if (id.isNotEmpty) {
          result[id] = replacement;
        }
      }
    }
    return result;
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
    if (raw is! List) {
      throw StateError('Pi Sidecar learn_loop 返回缺少 rules 数组。');
    }
    return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
  }

  @override
  Future<List<PiWebSearchResult>> webSearch({
    required String query,
    int limit = 5,
  }) async {
    final res = await _call('web_search', {
      'query': query,
      'limit': limit,
    }, timeout: const Duration(seconds: 25));
    final raw = res['results'];
    final results = <PiWebSearchResult>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          final title = item['title']?.toString().trim() ?? '';
          final url = item['url']?.toString().trim() ?? '';
          final snippet = item['snippet']?.toString().trim() ?? '';
          if (title.isNotEmpty && url.isNotEmpty) {
            results.add(
              PiWebSearchResult(title: title, url: url, snippet: snippet),
            );
          }
        }
      }
    }
    return results;
  }

  @override
  Future<void> resetSession(String sessionKey) async {
    if (_process == null) return;
    await _call('reset_session', {
      'sessionKey': sessionKey,
    }, timeout: const Duration(seconds: 10));
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _stdoutSub?.cancel();
    await _stderrSub?.cancel();
    final process = _process;
    _process = null;
    if (process != null) {
      await process.stdin.close();
      process.kill();
    }
    _failAllPending(StateError('PiSidecarClient disposed.'));
  }
}

PiSidecarClient createPlatformPiSidecarClient() => IoPiSidecarClient();

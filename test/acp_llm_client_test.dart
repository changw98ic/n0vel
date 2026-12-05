import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/llm/acp/acp_llm_client.dart' as platform;
import 'package:novel_writer/app/llm/acp/acp_llm_client_io.dart';
import 'package:novel_writer/app/llm/acp/acp_probe_manager_io.dart';
import 'package:novel_writer/app/llm/app_llm_connection_router.dart';
import 'package:novel_writer/app/llm/app_llm_client_types.dart';
import 'package:novel_writer/app/state/settings/settings_models.dart';

import 'test_support/fake_app_llm_client.dart';

void main() {
  late Directory fixture;
  late File script;
  late String dart;

  setUp(() async {
    fixture = await Directory.systemTemp.createTemp('n0vel-acp-test-');
    addTearDown(() => fixture.delete(recursive: true));
    script = await File('${fixture.path}/agent.dart').writeAsString(_agent);
    final executable = File(Platform.resolvedExecutable);
    final dartName = Platform.isWindows ? 'dart.exe' : 'dart';
    dart = executable.uri.pathSegments.last == dartName
        ? executable.path
        : File.fromUri(
            executable.uri.resolve('../../../dart-sdk/bin/$dartName'),
          ).path;
  });

  ({
    AcpLlmClient client,
    AcpProcessManager manager,
    Future<Process> child,
    Future<Directory> cwd,
  })
  launch(String mode, {String? reconnectMode, AcpAgent agent = AcpAgent.agy}) {
    final child = Completer<Process>();
    final cwd = Completer<Directory>();
    final manager = AcpProcessManager(
      agent: agent,
      customPath: dart,
      processStarter:
          (executable, arguments, {workingDirectory, environment}) async {
            expect(executable, dart);
            expect(arguments, agent.arguments);
            final isolated = Directory(workingDirectory!);
            expect(await isolated.list().toList(), isEmpty);
            expect(isolated.path, isNot(Directory.current.path));
            final process = await Process.start(executable, [
              script.path,
              child.isCompleted ? reconnectMode ?? mode : mode,
              fixture.path,
            ], workingDirectory: isolated.path);
            if (!child.isCompleted) {
              cwd.complete(isolated);
              child.complete(process);
            }
            return process;
          },
    );
    final client = AcpLlmClient.withProcessManager(manager);
    addTearDown(client.shutdownPhysicalDispatches);
    return (
      client: client,
      manager: manager,
      child: child.future,
      cwd: cwd.future,
    );
  }

  test(
    'probes models and streams permitted text while rejecting tool requests',
    () async {
      final run = launch('writing');
      final probe = await run.manager.probeConnection();
      expect(probe.available, isTrue);
      expect(probe.executablePath, dart);
      expect(probe.authenticated, isTrue);
      expect(probe.models, ['initial-model', 'test-model']);

      const parts = ['夜色', '降临。'];
      expect(await run.client.chatStream(_request()).toList(), parts);
      final progress = <String>[];
      final result = await run.client.chat(
        _request(onPartialText: progress.add),
      );
      expect(progress, parts);
      expect(result.text, parts.join());
      expect(result.promptTokens, 3);
      expect(result.completionTokens, 2);
      expect(result.totalTokens, 5);
      final permissions = File('${fixture.path}/permissions');
      expect(await permissions.readAsLines(), [
        'edit',
        'execute',
        'edit',
        'execute',
      ]);
      expect(await (await run.cwd).list().toList(), isEmpty);
    },
  );

  test(
    'starts every supported ACP executable with its documented arguments',
    () {
      expect(
        [
          for (final agent in AcpAgent.values)
            [agent.executable, ...agent.arguments],
        ],
        [
          ['agy', 'acp', '--stdio', '--sandbox', '--disable-telemetry'],
          ['codebuddy', '--acp'],
          ['deepseek-harness', 'acp'],
          ['qoder', '--acp'],
          ['codex-acp'],
          ['claude-agent-acp'],
          ['opencode', 'acp'],
          ['cursor-agent', 'acp'],
        ],
      );
    },
  );

  test(
    'discovers grouped model options and switches the configured model',
    () async {
      final run = launch('model-config', agent: AcpAgent.openCode);
      expect((await run.manager.probeConnection()).models, [
        'initial-model',
        'test-model',
      ]);
      final result = await run.client.chat(_request());
      expect(result.text, '夜色降临。');
    },
  );

  test(
    'requests an explicit model when the agent omits its model list',
    () async {
      final run = launch('no-model-list', agent: AcpAgent.codex);
      expect((await run.manager.probeConnection()).models, isEmpty);
      final result = await run.client.chat(_request());
      expect(result.text, '夜色降临。');
    },
  );

  test('reports a typed Codex failure returned with end_turn', () async {
    final run = launch('codex-failure', agent: AcpAgent.codex);
    final response = await run.client.chat(_request());
    expect(response.failureKind, AppLlmFailureKind.server);
    expect(response.detail, 'Connection to Codex was lost.');
  });

  test('times out and sends a session/cancel notification', () async {
    final run = launch('timeout');
    expect((await run.manager.probeConnection()).authenticated, isTrue);

    final result = await run.client.chat(_request(timeoutMs: 300));
    expect(result.failureKind, AppLlmFailureKind.timeout);
    expect(await _waitForFile(File('${fixture.path}/cancelled')), isNotEmpty);
    expect((await run.manager.probeConnection()).authenticated, isTrue);
  });

  test(
    'resets idle timeout on continuous streaming chunks exceeding single idle window',
    () async {
      final run = launch('streaming-slow');
      expect((await run.manager.probeConnection()).authenticated, isTrue);
      final chunks = <String>[];
      final result = await run.client.chat(
        _request(timeoutMs: 2000, onPartialText: chunks.add),
      );
      expect(result.failureKind, isNull);
      expect(chunks, ['第一段', '第二段', '第三段']);
      expect(result.text, '第一段第二段第三段');
      expect(result.totalTokens, 12);
    },
  );

  test('ignores blank output lines and rejects an empty end_turn', () async {
    final run = launch('empty');
    expect((await run.manager.probeConnection()).authenticated, isTrue);
    final result = await run.client.chat(_request());
    expect(result.failureKind, AppLlmFailureKind.invalidResponse);
    expect(result.detail, contains('未返回正文'));
  });

  test(
    'cancels on stream unsubscribe and reaps an unresponsive process',
    () async {
      final run = launch('unresponsive', reconnectMode: 'writing');
      final iterator = StreamIterator(run.client.chatStream(_request()));
      addTearDown(iterator.cancel);
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current, '等待');
      final otherRequest = run.client.chat(_request());
      await iterator.cancel();

      expect(await _waitForFile(File('${fixture.path}/cancelled')), isNotEmpty);
      final child = await run.child;
      await child.exitCode.timeout(const Duration(seconds: 8));
      expect((await otherRequest).text, '夜色降临。');
      await run.client.shutdownPhysicalDispatches();
      expect(await (await run.cwd).exists(), isFalse);
    },
  );

  test(
    'router reconnects while an old path closes and after shutdown',
    () async {
      final run = launch('ignore-sigterm', reconnectMode: 'writing');
      final router = AppLlmConnectionRouter(
        byokClient: FakeAppLlmClient(),
        acpClients: {AcpAgent.agy: run.client},
        acpAgent: () => AcpAgent.agy,
        managedAccountClient: FakeAppLlmClient(),
        connectionMode: () => AiConnectionMode.acp,
        acpModel: () => 'test-model',
        acpExecutablePath: () => ' $dart ',
      );
      expect((await run.manager.probeConnection()).authenticated, isTrue);
      var closed = false;
      final closing = router
          .shutdownAcpPath(AcpAgent.agy, dart)
          .then((_) => closed = true);
      expect(await _waitForFile(File('${fixture.path}/sigterm')), 'received');
      expect((await router.chat(_request())).text, '夜色降临。');
      expect(closed, isFalse);
      await closing;

      await router.shutdownPhysicalDispatches();
      expect((await router.chat(_request())).text, '夜色降临。');
      await router.shutdownPhysicalDispatches();
    },
    skip: Platform.isWindows,
  );

  test('reports required login through the probe, chat and stream', () async {
    final run = launch('unauthorized');
    final probe = await run.manager.probeConnection();
    expect(probe.available, isTrue);
    expect(probe.authenticated, isFalse);
    expect(probe.detail, '请先在终端运行 agy acp --login 完成登录');

    final result = await run.client.chat(_request());
    expect(result.failureKind, AppLlmFailureKind.unauthorized);
    expect(result.detail, contains('agy acp --login'));
    await expectLater(
      run.client.chatStream(_request()),
      emitsError(
        isA<AppLlmStreamException>().having(
          (error) => error.failureKind,
          'failure kind',
          AppLlmFailureKind.unauthorized,
        ),
      ),
    );
  });

  test(
    'shutdown waits for the process to exit and removes its isolated cwd',
    () async {
      final run = launch(Platform.isWindows ? 'writing' : 'ignore-sigterm');
      expect((await run.manager.probeConnection()).authenticated, isTrue);
      final child = await run.child;
      final cwd = await run.cwd;

      await run.client.shutdownPhysicalDispatches();
      final exit = await child.exitCode;
      if (!Platform.isWindows) {
        expect(exit, -ProcessSignal.sigkill.signalNumber);
        expect(await File('${fixture.path}/sigterm').exists(), isTrue);
      }
      expect(await cwd.exists(), isFalse);
    },
  );

  test(
    'returns a structured install error when the executable is missing',
    () async {
      final missing = '${fixture.path}/missing-agy';
      final manager = AcpProcessManager(customPath: missing);
      final client = platform.AcpLlmClient(customPath: missing);
      addTearDown(client.shutdownPhysicalDispatches);

      final result = await client.chat(_request());
      expect(result.failureKind, AppLlmFailureKind.network);
      expect(result.detail, contains('请安装 agy'));
      final probe = await manager.probeConnection();
      expect(probe.available, isFalse);
      expect(probe.executablePath, isNull);
      expect(probe.authenticated, isNull);
    },
  );
}

AppLlmChatRequest _request({
  int timeoutMs = 10000,
  void Function(String)? onPartialText,
}) => AppLlmChatRequest(
  baseUrl: '',
  apiKey: '',
  model: 'test-model',
  timeoutMs: timeoutMs,
  onPartialText: onPartialText,
  messages: const [
    AppLlmChatMessage(role: 'system', content: '保留叙述人称。'),
    AppLlmChatMessage(role: 'user', content: '接着写。'),
    AppLlmChatMessage(role: 'assistant', content: '灯熄了。'),
  ],
);

Future<String> _waitForFile(File file) async {
  final watch = Stopwatch()..start();
  while (!await file.exists() && watch.elapsed < const Duration(seconds: 3)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  return file.readAsString();
}

const _agent = r'''
import 'dart:convert';
import 'dart:io';

void send(Map<String, Object?> frame) {
  stdout.writeln(jsonEncode({'jsonrpc': '2.0', ...frame}));
}

void require(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<void> main(List<String> args) async {
  final mode = args[0];
  final fixture = args[1];
  if (mode == 'ignore-sigterm') {
    ProcessSignal.sigterm.watch().listen((_) {
      File('$fixture/sigterm').writeAsStringSync('received');
    });
  }
  var initialized = false;
  var sessionCount = 0;
  final models = <String, String>{};
  final active = <String, Object?>{};
  final permissions = <String, (String, String)>{};

  void update(String session, Map<String, Object?> text) {
    send({
      'method': 'session/update',
      'params': {
        'sessionId': session,
        'update': {'sessionUpdate': 'agent_message_chunk', ...text},
      },
    });
  }

  void ask(String session, String kind) {
    final id = '$session:$kind';
    permissions[id] = (session, kind);
    send({
      'id': id,
      'method': 'session/request_permission',
      'params': {
        'sessionId': session,
        'toolCall': {'toolCallId': id, 'title': kind, 'kind': kind},
        'options': [
          {'optionId': 'allow', 'name': 'Allow', 'kind': 'allow_once'},
        ],
      },
    });
  }

  void finish(String session, Map<String, Object?> result) {
    send({'id': active.remove(session), 'result': result});
  }

  await for (final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final frame = jsonDecode(line) as Map<String, dynamic>;
    require(frame['jsonrpc'] == '2.0', 'missing protocol marker');
    final params = frame['params'];
    final id = frame['id'];
    switch (frame['method']) {
      case 'initialize':
        require(!initialized, 'initialized more than once');
        require(params['protocolVersion'] == 1, 'protocol version');
        require(params['clientInfo']['name'] == 'n0vel', 'client name');
        require(params['clientInfo']['version'] == '1.0.0', 'client version');
        if (mode == 'codex-failure' || mode == 'no-model-list') {
          final air = params['clientCapabilities']['_meta']['jetbrains']['air'];
          require(air['version'] == 1 && air['capabilities'].single == 'sessionFailure', 'Codex failure capability');
        } else {
          require(params['clientCapabilities'].isEmpty, 'client capabilities');
        }
        initialized = true;
        if (mode == 'empty') stdout.writeln('   ');
        send({'id': id, 'result': {'protocolVersion': 1}});
      case 'session/new':
        require(initialized, 'initialize must precede new session');
        require(Directory(params['cwd']).resolveSymbolicLinksSync() == Directory.current.resolveSymbolicLinksSync(), 'isolated cwd');
        require(params['mcpServers'].isEmpty, 'MCP servers must be disabled');
        if (mode == 'unauthorized') {
          send({'id': id, 'error': {'code': -32000, 'message': 'Login required'}});
          continue;
        }
        if (params.containsKey('model')) {
          require(params['model'] == 'test-model', 'requested model');
        }
        final session = 'session-${++sessionCount}';
        models[session] = 'initial-model';
        send({
          'id': id,
          'result': {
            'sessionId': session,
            if (mode == 'model-config')
              'configOptions': [{
                'type': 'select', 'category': 'model', 'id': 'model-picker',
                'currentValue': 'initial-model',
                'options': [{'group': 'group', 'options': [
                  {'value': 'initial-model'}, {'value': 'test-model'},
                ]}],
              }]
            else if (mode != 'no-model-list') 'models': {
              'currentModelId': 'initial-model',
              'availableModels': [
                {'modelId': 'initial-model'},
                {'modelId': 'test-model'},
              ],
            },
          },
        });
      case 'session/set_config_option':
        require(params['configId'] == 'model-picker', 'config ID');
        models[params['sessionId']] = params['value'];
        send({'id': id, 'result': {'configOptions': []}});
      case 'session/set_model':
        require(models.containsKey(params['sessionId']), 'known session');
        models[params['sessionId']] = params['modelId'];
        send({'id': id, 'result': {}});
      case 'session/prompt':
        final session = params['sessionId'] as String;
        require(models[session] == 'test-model', 'model switch must precede prompt');
        final content = params['prompt'].single;
        final text = content['text'] as String;
        require(content['type'] == 'text', 'prompt content type');
        require(text.startsWith('你是小说写作助手。只输出纯文本。禁止调用任何工具'), 'writing instruction');
        require(text.contains('[system]\n保留叙述人称。\n\n[user]\n接着写。\n\n[assistant]\n灯熄了。'), 'compiled turns');
        active[session] = id;
        if (mode == 'codex-failure') {
          finish(session, {
            'stopReason': 'end_turn',
            '_meta': {'jetbrains': {'air': {
              'version': 1,
              'sessionFailure': {
                'category': 'connection',
                'severity': 'error',
                'title': 'Connection to Codex was lost.',
                'actions': ['retry', 'new_session'],
              },
            }}},
          });
        } else if (mode == 'empty') {
          finish(session, {'stopReason': 'end_turn'});
        } else if (mode == 'unresponsive') {
          update(session, {'delta': '等待'});
        } else if (mode == 'streaming-slow') {
          for (final part in const ['第一段', '第二段', '第三段']) {
            await Future<void>.delayed(const Duration(milliseconds: 800));
            update(session, {'delta': part});
            await stdout.flush();
          }
          finish(session, {
            'stopReason': 'end_turn',
            'usage': {'inputTokens': 5, 'outputTokens': 7, 'totalTokens': 12},
          });
        } else if (mode != 'timeout') {
          update(session, {'content': {'type': 'text', 'text': '夜色'}});
          ask(session, 'edit');
        }
      case 'session/cancel':
        final session = params['sessionId'] as String;
        require(!frame.containsKey('id'), 'cancel must be a notification');
        require(active.containsKey(session), 'cancel must address active prompt');
        File('$fixture/cancelled').writeAsStringSync(session);
        if (mode != 'unresponsive') {
          finish(session, {'stopReason': 'cancelled'});
        }
      case null:
        final (session, kind) = permissions.remove(id)!;
        require(frame['result']['outcome']['outcome'] == 'cancelled', 'permission must be denied');
        File('$fixture/permissions').writeAsStringSync('$kind\n', mode: FileMode.append);
        if (kind == 'edit') {
          ask(session, 'execute');
        } else {
          update(session, {'delta': '降临。'});
          finish(session, {
            'stopReason': 'end_turn',
            'usage': {'inputTokens': 3, 'outputTokens': 2, 'totalTokens': 5},
          });
        }
      default:
        throw StateError('Unexpected method: ${frame['method']}');
    }
    await stdout.flush();
  }
}
''';

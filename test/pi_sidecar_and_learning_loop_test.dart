import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/llm/pi/learning_loop_store.dart';
import 'package:novel_writer/app/llm/pi/pi_sidecar_client.dart';
import 'package:novel_writer/app/llm/pi/pi_sidecar_client_io.dart';

class _FakePiSidecarClient implements PiSidecarClient {
  List<PiLearningSample> lastSamples = const [];
  List<String> storedRules = [];
  List<String> returnedRules = const ['对白保持短促口语化', '段尾不加总结性旁白'];

  @override
  bool get isSupported => true;

  @override
  Future<PiSidecarHealth> health({String? projectId}) async =>
      PiSidecarHealth(available: true, learnedRules: List.from(storedRules));

  @override
  Future<List<String>> getRules(String projectId) async =>
      List.from(storedRules);

  @override
  Future<List<String>> setRules(String projectId, List<String> rules) async {
    storedRules = List.from(rules);
    return List.from(storedRules);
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
    onStatus?.call('正在思考…');
    onDelta?.call('收到');
    return '收到';
  }

  @override
  Future<PiCoCreateWorkPlan> coCreateWork({
    required String title,
    String genre = '',
    String premise = '',
    String feedback = '',
    PiCoCreateWorkPlan? previousPlan,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  }) async => const PiCoCreateWorkPlan(
    summary: '测试梗概',
    scenes: [],
    characters: [],
    worldNodes: [],
  );

  @override
  Future<Map<String, String>> batchRevise({
    required String projectId,
    required String draftText,
    required List<PiBatchRevisionMark> marks,
    required String storyContext,
    List<String>? learnedRules,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  }) async => {for (final m in marks) m.id: '${m.quotedText}（已修）'};

  @override
  Future<List<String>> runLearningLoop({
    required String projectId,
    required List<PiLearningSample> samples,
    required List<String> existingRules,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  }) async {
    lastSamples = samples;
    storedRules = [...existingRules, ...returnedRules];
    return List.from(storedRules);
  }

  @override
  Future<List<PiWebSearchResult>> webSearch({
    required String query,
    int limit = 5,
  }) async => const [
    PiWebSearchResult(
      title: '测试资料',
      url: 'https://example.com/research',
      snippet: '测试摘要内容',
    ),
  ];

  @override
  Future<void> resetSession(String sessionKey) async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  test('LearningLoopStore persists manual edits and distills rules', () async {
    final fake = _FakePiSidecarClient();
    final store = LearningLoopStore(sidecarClient: fake);
    addTearDown(store.dispose);

    store.recordRevisionSamples('p1', const [
      PiLearningSample(
        quoted: '空气仿佛凝固了。',
        suggested: '屋里一时没人说话。',
        finalText: '屋里一时没人说话。',
        outcome: 'accepted',
        note: '去AI味',
      ),
    ]);
    expect(store.pendingSamplesForProject('p1'), hasLength(1));

    final rules = await store.distillNow(projectId: 'p1');
    expect(rules, ['对白保持短促口语化', '段尾不加总结性旁白']);
    expect(store.pendingSamplesForProject('p1'), isEmpty);
    expect(fake.lastSamples, hasLength(1));

    await store.addManualRule('p1', '避免频繁使用省略号');
    expect(fake.storedRules, contains('避免频繁使用省略号'));

    await store.removeRule('p1', '对白保持短促口语化');
    expect(fake.storedRules, isNot(contains('对白保持短促口语化')));
  });

  test(
    'compiled Pi sidecar handles concurrent health, rules persistence, HTTPS check, and turn-2 401',
    () async {
      final binary = File('sidecar/pi-agent/dist/n0vel-pi-sidecar');
      if (!binary.existsSync()) return;

      final client = IoPiSidecarClient(executableOverride: binary.path);
      addTearDown(client.dispose);

      final results = await Future.wait([
        client.health(projectId: 'p-concurrent'),
        client.health(projectId: 'p-concurrent'),
      ]);
      expect(results[0].available, isTrue);
      expect(results[1].available, isTrue);
      expect(results[0].pid, isNotNull);
      expect(results[0].pid, equals(results[1].pid));

      final saved = await client.setRules('p-persist', ['RULE-A']);
      expect(saved, ['RULE-A']);
      final reloaded = await client.getRules('p-persist');
      expect(reloaded, ['RULE-A']);

      await expectLater(
        client.chat(
          sessionKey: 'http-reject',
          message: 'hello',
          storyContext: '',
          draftExcerpt: '',
          openMarkCount: 0,
          providerConfig: const PiProviderConfig(
            provider: 'openai-compatible',
            model: 'test-model',
            apiKey: 'sk-test',
            baseUrl: 'http://example.com/v1',
          ),
        ),
        throwsA(isA<StateError>()),
      );

      var turnCount = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        await utf8.decoder.bind(req).join();
        turnCount++;
        if (turnCount == 1) {
          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          req.response.write(
            'data: {"id":"c1","object":"chat.completion.chunk","created":1,"model":"test-model","choices":[{"index":0,"delta":{"role":"assistant","content":"第一轮正常回复"},"finish_reason":null}]}\n\n',
          );
          req.response.write(
            'data: {"id":"c1","object":"chat.completion.chunk","created":1,"model":"test-model","choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}\n\n',
          );
          req.response.write('data: [DONE]\n\n');
          await req.response.close();
        } else {
          req.response.statusCode = 401;
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"error":{"message":"invalid api key"}}');
          await req.response.close();
        }
      });

      final provider = PiProviderConfig(
        provider: 'openai-compatible',
        model: 'test-model',
        apiKey: 'sk-test',
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
      );
      final firstReply = await client.chat(
        sessionKey: 'turn-401-session',
        message: '第一轮问题',
        storyContext: '',
        draftExcerpt: '',
        openMarkCount: 0,
        providerConfig: provider,
      );
      expect(firstReply, '第一轮正常回复');

      await expectLater(
        client.chat(
          sessionKey: 'turn-401-session',
          message: '第二轮问题',
          storyContext: '',
          draftExcerpt: '',
          openMarkCount: 0,
          providerConfig: provider,
        ),
        throwsA(isA<StateError>()),
      );
    },
  );

  test(
    'IoPiSidecarClient propagates stderr on exit, rejects missing result object, and survives noisy stdout',
    () async {
      final dir = await Directory.systemTemp.createTemp('pi-sidecar-diag-');
      addTearDown(() => dir.delete(recursive: true));
      final executable = File(Platform.resolvedExecutable);
      final dartName = Platform.isWindows ? 'dart.exe' : 'dart';
      final dartBin = executable.uri.pathSegments.last == dartName
          ? executable.path
          : File.fromUri(
              executable.uri.resolve('../../../dart-sdk/bin/$dartName'),
            ).path;

      // 1) Process exits with stderr -> error message includes stderr text
      final crashScript = await File('${dir.path}/crash.dart').writeAsString('''
import 'dart:convert';
import 'dart:io';
void main() async {
  await for (final _ in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    stderr.writeln('fatal-sidecar-boot-reason');
    await stderr.flush();
    exit(42);
  }
}
''');
      final crashClient = IoPiSidecarClient(
        executableOverride: dartBin,
        argumentsOverride: [crashScript.path],
      );
      addTearDown(crashClient.dispose);
      await expectLater(
        crashClient.getRules('p1'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('exitCode=42'),
              contains('fatal-sidecar-boot-reason'),
            ),
          ),
        ),
      );

      // 2) ok=true with non-map result throws FormatException; noisy stdout doesn't break next valid response
      final protoScript = await File('${dir.path}/proto.dart').writeAsString('''
import 'dart:convert';
import 'dart:io';
void main() async {
  var count = 0;
  await for (final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final req = jsonDecode(line) as Map<String, dynamic>;
    count++;
    stdout.writeln('not-json-noise-line');
    if (count == 1) {
      stdout.writeln(jsonEncode({'id': req['id'], 'ok': true, 'result': null}));
    } else {
      stdout.writeln(jsonEncode({'id': req['id'], 'ok': true, 'result': {'rules': ['R1']}}));
    }
    await stdout.flush();
  }
}
''');
      final protoClient = IoPiSidecarClient(
        executableOverride: dartBin,
        argumentsOverride: [protoScript.path],
      );
      addTearDown(protoClient.dispose);
      await expectLater(
        protoClient.getRules('p1'),
        throwsA(isA<FormatException>()),
      );
      expect(await protoClient.getRules('p1'), ['R1']);
    },
  );

  test('IoPiSidecarClient cancels a timed-out chat before the retry', () async {
    final dir = await Directory.systemTemp.createTemp('pi-sidecar-cancel-');
    addTearDown(() => dir.delete(recursive: true));
    final executable = File(Platform.resolvedExecutable);
    final dartName = Platform.isWindows ? 'dart.exe' : 'dart';
    final dartBin = executable.uri.pathSegments.last == dartName
        ? executable.path
        : File.fromUri(
            executable.uri.resolve('../../../dart-sdk/bin/$dartName'),
          ).path;
    final script = await File('${dir.path}/hang.dart').writeAsString('''
import 'dart:convert';
import 'dart:io';
void main() async {
  var chatCount = 0;
  var cancelReceived = false;
  await for (final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final req = jsonDecode(line) as Map<String, dynamic>;
    final id = req['id'];
    final method = req['method'];
    if (method == 'cancel_chat') {
      cancelReceived = true;
      stdout.writeln(jsonEncode({'id': id, 'ok': true, 'result': {'cancelled': true}}));
      await stdout.flush();
      continue;
    }
    if (method == 'chat') {
      chatCount++;
      if (chatCount == 1) continue;
      stdout.writeln(jsonEncode({
        'id': id,
        'ok': true,
        'result': {'text': cancelReceived ? '重试成功' : '缺少取消'},
      }));
      await stdout.flush();
      continue;
    }
    stdout.writeln(jsonEncode({'id': id, 'ok': false, 'error': 'unexpected'}));
    await stdout.flush();
  }
}
''');
    final client = IoPiSidecarClient(
      executableOverride: dartBin,
      argumentsOverride: [script.path],
      chatTimeout: const Duration(milliseconds: 200),
    );
    addTearDown(client.dispose);
    await expectLater(
      client.chat(
        sessionKey: 'cancel-session',
        message: '同一个问题',
        storyContext: '',
        draftExcerpt: '',
        openMarkCount: 0,
      ),
      throwsA(isA<TimeoutException>()),
    );
    final reply = await client.chat(
      sessionKey: 'cancel-session',
      message: '同一个问题',
      storyContext: '',
      draftExcerpt: '',
      openMarkCount: 0,
    );
    expect(reply, '重试成功');
  });

  test('IoPiSidecarClient resets chat timeout on streaming progress', () async {
    final dir = await Directory.systemTemp.createTemp('pi-sidecar-progress-');
    addTearDown(() => dir.delete(recursive: true));
    final executable = File(Platform.resolvedExecutable);
    final dartName = Platform.isWindows ? 'dart.exe' : 'dart';
    final dartBin = executable.uri.pathSegments.last == dartName
        ? executable.path
        : File.fromUri(
            executable.uri.resolve('../../../dart-sdk/bin/$dartName'),
          ).path;
    final script = await File('${dir.path}/progress.dart').writeAsString('''
import 'dart:async';
import 'dart:convert';
import 'dart:io';
void main() async {
  var chatCount = 0;
  await for (final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final req = jsonDecode(line) as Map<String, dynamic>;
    final id = req['id'];
    final method = req['method'];
    if (method == 'health') {
      stdout.writeln(jsonEncode({'id': id, 'ok': true, 'result': {'skills': [], 'learnedRules': [], 'availableModels': []}}));
      await stdout.flush();
      continue;
    }
    if (method == 'cancel_chat') {
      stdout.writeln(jsonEncode({'id': id, 'ok': true, 'result': {'cancelled': true}}));
      await stdout.flush();
      continue;
    }
    if (method != 'chat') {
      stdout.writeln(jsonEncode({'id': id, 'ok': false, 'error': 'unexpected'}));
      await stdout.flush();
      continue;
    }
    chatCount++;
    if (chatCount == 1) {
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 80));
        stdout.writeln(jsonEncode({'event': 'delta', 'id': id, 'text': '片段\$i'}));
        await stdout.flush();
      }
      stdout.writeln(jsonEncode({'id': id, 'ok': true, 'result': {'text': '持续输出完成'}}));
      await stdout.flush();
    } else {
      stdout.writeln(jsonEncode({'event': 'delta', 'id': id, 'text': '开头'}));
      await stdout.flush();
    }
  }
}
''');
    final client = IoPiSidecarClient(
      executableOverride: dartBin,
      argumentsOverride: [script.path],
      chatTimeout: const Duration(milliseconds: 200),
    );
    addTearDown(client.dispose);
    expect((await client.health()).available, isTrue);
    final deltas = <String>[];
    final reply = await client.chat(
      sessionKey: 'progress-session',
      message: '持续输出',
      storyContext: '',
      draftExcerpt: '',
      openMarkCount: 0,
      onDelta: deltas.add,
    );
    expect(reply, '持续输出完成');
    expect(deltas.join(), '片段0片段1片段2片段3片段4');
    await expectLater(
      client.chat(
        sessionKey: 'progress-session',
        message: '中途卡住',
        storyContext: '',
        draftExcerpt: '',
        openMarkCount: 0,
      ),
      throwsA(
        isA<TimeoutException>().having(
          (error) => error.message,
          'message',
          allOf(contains('200ms'), isNot(contains('0s'))),
        ),
      ),
    );
    expect((await client.health()).available, isTrue);
  });

  test(
    'IoPiSidecarClient cleans up pending cancel_chat when sidecar does not reply',
    () async {
      final dir = await Directory.systemTemp.createTemp('pi-sidecar-cleanup-');
      addTearDown(() => dir.delete(recursive: true));
      final executable = File(Platform.resolvedExecutable);
      final dartName = Platform.isWindows ? 'dart.exe' : 'dart';
      final dartBin = executable.uri.pathSegments.last == dartName
          ? executable.path
          : File.fromUri(
              executable.uri.resolve('../../../dart-sdk/bin/$dartName'),
            ).path;
      final script = await File('${dir.path}/cleanup.dart').writeAsString('''
import 'dart:convert';
import 'dart:io';
void main() async {
  var chatCount = 0;
  String? staleCancelId;
  await for (final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final req = jsonDecode(line) as Map<String, dynamic>;
    final id = req['id'];
    final method = req['method'];
    if (method == 'cancel_chat') {
      staleCancelId = id as String?;
      continue;
    }
    if (method == 'chat') {
      chatCount++;
      if (chatCount == 1) continue;
      if (staleCancelId != null) {
        stdout.writeln(jsonEncode({'id': staleCancelId, 'ok': true, 'result': {'cancelled': true}}));
        await stdout.flush();
        staleCancelId = null;
      }
      stdout.writeln(jsonEncode({'id': id, 'ok': true, 'result': {'text': '恢复成功'}}));
      await stdout.flush();
      continue;
    }
    stdout.writeln(jsonEncode({'id': id, 'ok': true, 'result': {'skills': [], 'learnedRules': [], 'availableModels': []}}));
    await stdout.flush();
  }
}
''');
      final logged = <String>[];
      final cancelTimeoutLogged = Completer<void>();
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) {
          logged.add(message);
          if (message.contains('取消超时对话失败') &&
              !cancelTimeoutLogged.isCompleted) {
            cancelTimeoutLogged.complete();
          }
        }
        originalDebugPrint(message, wrapWidth: wrapWidth);
      };
      addTearDown(() => debugPrint = originalDebugPrint);
      final client = IoPiSidecarClient(
        executableOverride: dartBin,
        argumentsOverride: [script.path],
        chatTimeout: const Duration(milliseconds: 100),
      );
      addTearDown(client.dispose);
      await expectLater(
        client.chat(
          sessionKey: 'cleanup-session',
          message: '第一次会超时',
          storyContext: '',
          draftExcerpt: '',
          openMarkCount: 0,
        ),
        throwsA(isA<TimeoutException>()),
      );
      await cancelTimeoutLogged.future.timeout(const Duration(seconds: 2));
      final reply = await client.chat(
        sessionKey: 'cleanup-session',
        message: '第二次恢复',
        storyContext: '',
        draftExcerpt: '',
        openMarkCount: 0,
      );
      expect(reply, '恢复成功');
      expect(logged.where((line) => line.contains('收到未匹配请求')), isNotEmpty);
      await client.dispose().timeout(const Duration(seconds: 2));
    },
  );
}

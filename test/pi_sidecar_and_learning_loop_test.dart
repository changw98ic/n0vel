import 'dart:convert';
import 'dart:io';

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
}

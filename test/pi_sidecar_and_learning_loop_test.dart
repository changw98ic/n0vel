import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/llm/pi/learning_loop_store.dart';
import 'package:novel_writer/app/llm/pi/pi_sidecar_client.dart';
import 'package:novel_writer/app/llm/pi/pi_sidecar_client_io.dart';

class _FakePiSidecarClient implements PiSidecarClient {
  List<PiLearningSample> lastSamples = const [];
  List<String> returnedRules = const ['对白保持短促口语化', '段尾不加总结性旁白'];

  @override
  bool get isSupported => true;

  @override
  Future<PiSidecarHealth> health({String? projectId}) async =>
      const PiSidecarHealth(available: true);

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
    onDelta?.call('收到');
    return '收到';
  }

  @override
  Future<List<String>> runLearningLoop({
    required String projectId,
    required List<PiLearningSample> samples,
    required List<String> existingRules,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  }) async {
    lastSamples = samples;
    return [...existingRules, ...returnedRules];
  }

  @override
  Future<void> resetSession(String sessionKey) async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  test('LearningLoopStore records samples, distills rules, and allows edits', () async {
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

    store.addManualRule('p1', '避免频繁使用省略号');
    expect(store.rulesForProject('p1'), contains('避免频繁使用省略号'));

    store.removeRule('p1', '对白保持短促口语化');
    expect(store.rulesForProject('p1'), isNot(contains('对白保持短促口语化')));
  });

  test('compiled Pi sidecar binary responds to health with built-in skills', () async {
    final binary = File('sidecar/pi-agent/dist/n0vel-pi-sidecar');
    if (!binary.existsSync()) return;

    final client = IoPiSidecarClient(executableOverride: binary.path);
    addTearDown(client.dispose);

    final health = await client.health(projectId: 'smoke-test');
    expect(health.available, isTrue);
    expect(health.engine, 'pi-sdk');
    expect(
      health.skills.map((s) => s.name),
      containsAll([
        'editor-identity',
        'writing-craft',
        'batch-revision',
        'learning-loop',
      ]),
    );
  });
}

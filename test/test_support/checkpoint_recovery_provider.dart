import 'package:novel_writer/app/llm/app_llm_client.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';

import 'fake_app_llm_client.dart';

const checkpointRecoveryProse =
    '「仓库编号在哪？你刚才藏起来的那页上写了什么？」阿岚拍住账页。'
    '线人把手缩回袖口。'
    '「编号在纸角，你只能抄一遍。」'
    '阿岚把账页压在灯下，正要提笔，门外却传来脚步声。';

Future<AppSettingsStore> checkpointRecoverySettings(
  FakeAppLlmClient client,
) async {
  final settings = AppSettingsStore(
    storage: InMemoryAppSettingsStorage(),
    llmClient: client,
  );
  await settings.save(
    providerName: 'Local Test',
    baseUrl: 'http://127.0.0.1:1234/v1',
    model: 'test-model',
    apiKey: '',
    timeout: const AppLlmTimeoutConfig.uniform(30000),
    maxTokens: 4096,
  );
  return settings;
}

String checkpointRecoveryTask(AppLlmChatRequest request) =>
    request.messages.last.content.split('\n').first;

AppLlmChatResult checkpointRecoveryResponse(
  AppLlmChatRequest request, {
  String prose = checkpointRecoveryProse,
}) {
  final task = checkpointRecoveryTask(request);
  final text = switch (task) {
    '任务：scene_director_polish' => '目标：取得编号\n冲突：线人拒绝开口\n推进：线人交出仓库编号\n约束：不改动主线事实',
    '任务：scene_roleplay_turn' =>
      '意图：问出编号\n可见动作：阿岚压住账页\n对白：仓库编号在哪？\n内心：必须问出来\n正文片段：阿岚把账页压在灯下。',
    '任务：scene_roleplay_arbitrate' => '事实：线人交出仓库编号\n状态：逼问结束\n压力：降低\n收束：是',
    '任务：scene_stage_narration' =>
      '舞台事实：铁棚下亮着灯\n环境氛围：雨声密集\n可见证据：纸角有水痕\n边界：仅记录公开事实',
    '任务：scene_beat_resolve' =>
      '[动作] @narrator 阿岚封住线人的退路\n[事实] @narrator 线人交出仓库编号',
    '任务：scene_editorial' || '任务：language_polish' => prose,
    '任务：scene_quality_scoring' =>
      '文笔：96\n连贯：96\n角色：96\n完整：96\n文风：96\n修辞：96\n节奏：96\n忠实：96\n综合：96\n总结：通过。',
    final task
        when task.startsWith('任务：scene_judge_review:') ||
            task.startsWith('任务：scene_consistency_review:') =>
      '决定：PASS\n原因：事实和人物行为一致。',
    _ => throw StateError('Unexpected generation request: $task'),
  };
  return AppLlmChatResult.success(text: text);
}

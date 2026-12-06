import '../domain/contracts/settings_contract.dart';

import 'prompt_string_utils.dart';
import 'scene_cast_roleplay_policy.dart';
import 'scene_runtime_models.dart' show SceneBrief;
import 'scene_stage_narrator.dart';
import 'story_generation_pass_retry.dart';
import 'story_prompt_registry.dart';
import 'scene_pipeline_models.dart';
import 'scene_roleplay_session_models.dart';
import 'story_prompt_templates.dart';
import 'formal_evaluation_policy.dart';
import 'generation_evidence_fingerprints.dart';

/// Generates prose only from resolved [SceneBeat]s and allowed narration state.
///
/// Unlike [SceneProseGenerator] which operates on raw role-summary text,
/// the editorial generator stitches beats into coherent prose, preserving
/// factual boundaries established by the resolver.
class SceneEditorialGenerator {
  SceneEditorialGenerator({
    required StoryGenerationSettingsContract settingsStore,
  }) : _settingsStore = settingsStore;

  final StoryGenerationSettingsContract _settingsStore;

  /// Build scene-position and hook warning lines for the editorial user prompt.
  static String buildUserPrompt({
    required SceneBrief brief,
    required int attempt,
  }) {
    final isFirstScene = brief.sceneIndex == 0;
    final isLastScene =
        brief.totalScenesInChapter > 0 &&
        brief.sceneIndex == brief.totalScenesInChapter - 1;
    final dialogueBudget = (brief.targetLength * 0.35).ceil();
    final dialogueShape = dialogueBudget >= 8 * 18
        ? '安排至少8个「」对白回合，让至少4轮改变事实、选择、关系或压力。'
        : '用「」标出短促的问答，回合数随本场篇幅和冲突安排。'
              '用对白交代诉求、试探和答复，把身体动作写进叙述。关键证据和决定只交代一次。';

    return [
      '本章场景位置：第${brief.sceneIndex + 1}个场景（共${brief.totalScenesInChapter}个）',
      if (isFirstScene)
        '⚠️ 这是本章首个场景。开头硬约束：第一句禁止环境白描。最终输出前必须逐项自检：前100字同时出现动作动词(冲/跑/抓/摔/撞/翻/喊/拍/推/拉/砸/踢)和悬念词(突然/竟然/意外/发现/秘密/失踪)，或以「」对白/疑问句开头；前20字内出现句号形成短句冲击。不得只满足“有动作”一项。首场还必须在前两段明确“异常或风险 → 主角此刻要什么 → 谁/什么阻碍 → 行动后风险或线索如何变化”的因果链。参考："「谁动过它？」柳溪拍上终端，突然发现时间戳不对。"',
      if (isLastScene)
        '⚠️ 这是本章最后场景。末段须留下未回答的问题、未完成动作或正在逼近的威胁。用问句明确未决问题，或用“正要”“还没”等词写清哪一步被打断。末段聚焦角色当下看到、听到或正在做的事。',
      if (brief.targetBeat.trim().isNotEmpty)
        '【目标节拍】${brief.targetBeat.trim()}。把关键线索写成具体行动或对白，明确谁认出线索、认出了什么，再写角色据此采取的行动。',
      if (brief.sceneSummary.isNotEmpty)
        '【场景道具约束】场景概要：${brief.sceneSummary.length > 60 ? '${brief.sceneSummary.substring(0, 57)}...' : brief.sceneSummary}。所有角色互动的物品必须在场景中合理存在。禁止引入与场景矛盾的现代便利设施。',
      '【最终交稿机械自检】$dialogueShape按本场目标长度预留不少于$dialogueBudget个中文对白字；对白必须占全文至少35%（25%以下会被直接拒稿）。删除多余心理解释和环境白描，每两段至少一段含对白。未满足时先改稿，不能提交。',
    ].join('\n');
  }

  /// Generate an editorial draft from resolved beats.
  ///
  /// [reviewFeedback] from a previous attempt is included for rewrite passes.
  /// [previousProse] is the full text of the previous attempt so the model can
  /// see what it wrote and make targeted improvements.
  Future<SceneEditorialDraft> generate({
    required SceneTaskCard taskCard,
    required List<SceneBeat> resolvedBeats,
    required List<LightContextCapsule> capsules,
    required int attempt,
    SceneRoleplaySession? roleplaySession,
    String? reviewFeedback,
    String? previousProse,
  }) async {
    final noContentRedraw = _noContentRedraw;
    FormalEvaluationPolicy.rejectLocalFallbackRequest(
      taskCard.metadata,
      formalExecution: taskCard.brief.formalExecution,
    );
    FormalEvaluationPolicy.rejectLocalFallbackRequest(
      taskCard.brief.metadata,
      formalExecution: taskCard.brief.formalExecution,
    );
    if (taskCard.metadata['localEditorialOnly'] == true ||
        taskCard.brief.metadata['localEditorialOnly'] == true) {
      if (noContentRedraw) {
        throw StoryGenerationEvidencePreflightFailure(
          'no-redraw scene editorial cannot use a local-only draft',
        );
      }
      return _localDraft(
        taskCard: taskCard,
        resolvedBeats: resolvedBeats,
        attempt: attempt,
        roleplaySession: roleplaySession,
      );
    }

    final l = StoryPromptTemplates.locale;
    final hardLimit = taskCard.brief.targetLength < 1
        ? 800
        : taskCard.brief.targetLength * 2;
    final isRevision = previousProse != null && previousProse.trim().isNotEmpty;
    final roleplayDraft = isRevision
        ? null
        : roleplaySession?.toRoleplayDraftPromptText(maxChars: hardLimit * 2);
    final noninteractiveCastBoundary = noninteractiveCastBoundaryText(
      taskCard.brief,
    );
    final dialogueRepairDirective = _dialogueRepairDirective(reviewFeedback);
    final rejectedEvidenceDirective = buildRejectedEvidenceDirective(
      reviewFeedback,
    );
    final promptIdentity = StoryPromptRegistry.production.invocation(
      stageId: 'editorial',
      callSiteId: 'scene-editorial-generator',
    );
    final stageCapsules = _stageCapsules(capsules);
    final retrievalCapsules = _retrievalCapsules(capsules);
    final hasRoleplay = roleplaySession != null && !roleplaySession.isEmpty;
    final resolvedVariables = <String, Object?>{
      'sceneTitle': PromptStringUtils.compact(
        taskCard.brief.sceneTitle,
        maxChars: 40,
      ),
      'targetLength': taskCard.brief.targetLength,
      'hardLimit': hardLimit,
      'briefInstructions': buildUserPrompt(
        brief: taskCard.brief,
        attempt: attempt,
      ),
      'sceneSummary': PromptStringUtils.compact(
        taskCard.brief.sceneSummary,
        maxChars: 120,
      ),
      'noninteractiveBoundary': noninteractiveCastBoundary,
      'roleplayDraftBlock': roleplayDraft != null && roleplayDraft.isNotEmpty
          ? '角色扮演正文草稿：\n$roleplayDraft\n润色边界：以公开裁决为准，从角色片段中选用与裁决一致的动作和对白，保留行动者与事件顺序；补顺段落衔接、语气和节奏。'
          : '',
      'resolvedBeats': _formatBeats(resolvedBeats),
      'stageContext': stageCapsules.isEmpty
          ? ''
          : '场景旁白/舞台信息（权威场景源）：${PromptStringUtils.mapJoin(stageCapsules, (c) => c.summary, separator: l.listSeparator)}',
      'retrievalContext': retrievalCapsules.isEmpty
          ? ''
          : '${l.contextLabel}${l.colon}${PromptStringUtils.mapJoin(retrievalCapsules, (c) => c.summary, separator: l.listSeparator)}',
      'roleplayProcess': hasRoleplay
          ? '角色扮演公开裁决：\n${roleplaySession.publicAdjudication}'
          : '',
      'roleplayGuidance': hasRoleplay
          ? '正文以公开裁决为准。保留每个关键行动的执行者、发生顺序和促成行动的条件。可以调整对白表达，保留问答促成的选择。'
          : '',
      'attempt': attempt,
      'dialogueDirective': dialogueRepairDirective ?? '',
      'rejectedEvidenceDirective': rejectedEvidenceDirective ?? '',
      'reviewFeedback': reviewFeedback == null
          ? ''
          : '${l.editorialFeedbackLabel}${l.colon}${reviewFeedback.trim()}',
      'previousProseBlock': isRevision
          ? '上一版正文（请在此版基础上针对性修改）：\n${previousProse.trim()}'
          : '',
    };
    final messages = promptIdentity.render(resolvedVariables).messages;
    final evidence = noContentRedraw
        ? StoryGenerationAttemptEvidenceCapture()
        : null;
    final result = await requestFormalStoryGenerationPassWithRetry(
      settingsStore: _settingsStore,
      promptInvocation: promptIdentity,
      promptInvocationEvidence: promptIdentity.evidence(
        messages,
        resolvedVariables: resolvedVariables,
      ),
      onAttemptEvidence: evidence?.record,
      messages: messages,
    );
    _requireCompleteNoRedrawEvidence(
      noContentRedraw: noContentRedraw,
      evidence: evidence,
    );

    if (!result.succeeded || result.text == null) {
      throw StateError(result.detail ?? 'Scene editorial generation failed.');
    }

    final returnedText = result.text!;
    final text = noContentRedraw ? returnedText : returnedText.trim();
    if (text.trim().isEmpty &&
        (noContentRedraw ||
            FormalEvaluationPolicy.isActive(
              taskCard.brief.metadata,
              formalExecution: taskCard.brief.formalExecution,
            ))) {
      throw StateError('formal scene editorial generation returned empty text');
    }
    final source = evidence != null && evidence.attempts.isNotEmpty
        ? evidence.attempts.last
        : null;
    final expectedDigest = ArtifactDigest.fromUtf8String(text);
    if (noContentRedraw &&
        (source == null ||
            source.logicalAttemptId == null ||
            !source.succeeded ||
            source.callSiteId != 'scene-editorial-generator' ||
            !_sameArtifactDigest(source.artifactDigest, expectedDigest))) {
      throw StoryGenerationEvidenceIntegrityFailure(
        'editorial prose is not the exact successful formal provider artifact',
      );
    }
    return SceneEditorialDraft(
      text: text,
      beatCount: resolvedBeats.length,
      attempt: attempt,
      sourceLogicalAttemptId: source?.logicalAttemptId,
      sourceCallSiteId: source?.callSiteId,
    );
  }

  bool get _noContentRedraw =>
      StoryGenerationRetryScope.current?.allowsContentRedraw == false;

  String? _dialogueRepairDirective(String? reviewFeedback) {
    if (reviewFeedback == null || !reviewFeedback.contains('对话占比')) {
      return null;
    }
    final match = RegExp(r'还需增加约(\d+)个中文对白字').firstMatch(reviewFeedback);
    final needed = match == null ? '至少120' : '至少${match.group(1)}';
    return '【本轮唯一机械修复】上一版对白不足。保留已通过的事实和动作，但把连续叙述改写为角色之间有因果回应的「」对白；'
        '本轮净增加$needed个中文对白字，并把总对白占比推到35%以上。'
        '不要解释计数、不要输出提纲或自检过程，只输出修复后的正文。';
  }

  static String? buildRejectedEvidenceDirective(String? reviewFeedback) {
    if (reviewFeedback == null || reviewFeedback.trim().isEmpty) return null;
    if (reviewFeedback.startsWith('【本轮仅修复以下已验证缺口】')) return null;
    final rejected = <String>{
      for (final match in RegExp(
        r'[“「]([^”」]{2,24})[”」]',
      ).allMatches(reviewFeedback))
        if (match.group(1)?.trim().isNotEmpty ?? false) match.group(1)!.trim(),
    };
    if (rejected.isEmpty) return null;
    return '【已证伪元素不得复用】评审已确认以下元素或状态会导致事实/物理一致性失败：'
        '${rejected.join('、')}。本轮必须删除、替换或解释其因果，不能原样保留；'
        '先修复这些证据冲突，再润色其余文本。';
  }

  String _formatBeats(List<SceneBeat> beats) {
    final l = StoryPromptTemplates.locale;
    if (beats.isEmpty) return '${l.sceneBeatsLabel}${l.colon}${l.noneLabel}';
    String kindLabel(SceneBeatKind k) => switch (k) {
      SceneBeatKind.fact => l.beatFact,
      SceneBeatKind.dialogue => l.beatDialogue,
      SceneBeatKind.action => l.beatAction,
      SceneBeatKind.internal => l.beatInternal,
      SceneBeatKind.narration => l.beatNarration,
    };
    final buf = StringBuffer('${l.sceneBeatsLabel}${l.colon}');
    for (final b in beats) {
      buf
        ..writeln()
        ..write('[${kindLabel(b.kind)}]@${b.sourceCharacterId} ${b.content}');
    }
    return buf.toString();
  }

  List<LightContextCapsule> _stageCapsules(List<LightContextCapsule> capsules) {
    return [
      for (final capsule in capsules)
        if (capsule.intent.toolName == SceneStageNarrator.capsuleToolName)
          capsule,
    ];
  }

  List<LightContextCapsule> _retrievalCapsules(
    List<LightContextCapsule> capsules,
  ) {
    return [
      for (final capsule in capsules)
        if (capsule.intent.toolName != SceneStageNarrator.capsuleToolName)
          capsule,
    ];
  }

  SceneEditorialDraft _localDraft({
    required SceneTaskCard taskCard,
    required List<SceneBeat> resolvedBeats,
    required int attempt,
    SceneRoleplaySession? roleplaySession,
  }) {
    final roleplayDraft = roleplaySession?.roleplayDraft.trim();
    if (roleplayDraft != null && roleplayDraft.isNotEmpty) {
      return SceneEditorialDraft(
        text: roleplayDraft,
        beatCount: resolvedBeats.length,
        attempt: attempt,
      );
    }
    final parts = <String>[];
    final summary = taskCard.brief.sceneSummary.trim();
    if (summary.isNotEmpty) {
      parts.add(summary);
    }
    for (final beat in resolvedBeats) {
      final content = beat.content.trim();
      if (content.isEmpty || parts.contains(content)) {
        continue;
      }
      final characterName = _characterName(taskCard, beat.sourceCharacterId);
      parts.add(switch (beat.kind) {
        SceneBeatKind.dialogue =>
          characterName.isEmpty ? '“$content”' : '$characterName说：“$content”',
        SceneBeatKind.action =>
          characterName.isEmpty ? content : '$characterName$content',
        SceneBeatKind.internal =>
          characterName.isEmpty ? content : '$characterName心中确认：$content',
        SceneBeatKind.fact || SceneBeatKind.narration => content,
      });
    }
    final text = parts.isEmpty
        ? taskCard.brief.targetBeat.trim()
        : parts.join('。');
    return SceneEditorialDraft(
      text: text.trim(),
      beatCount: resolvedBeats.length,
      attempt: attempt,
    );
  }

  String _characterName(SceneTaskCard taskCard, String characterId) {
    for (final member in taskCard.cast) {
      if (member.characterId == characterId) {
        return member.name;
      }
    }
    return '';
  }
}

void _requireCompleteNoRedrawEvidence({
  required bool noContentRedraw,
  required StoryGenerationAttemptEvidenceCapture? evidence,
}) {
  if (!noContentRedraw) return;
  if (evidence == null || !evidence.toEnvelope().evidenceComplete) {
    throw StoryGenerationEvidencePreflightFailure(
      'no-redraw scene editorial produced incomplete attempt evidence',
    );
  }
}

bool _sameArtifactDigest(ArtifactDigest? left, ArtifactDigest right) =>
    left != null &&
    left.domainTag == right.domainTag &&
    left.byteLength == right.byteLength &&
    left.digest == right.digest;

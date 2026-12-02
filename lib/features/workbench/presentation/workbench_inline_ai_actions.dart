import 'package:flutter/material.dart';

import '../../../app/state/app_ai_history_store.dart';
import '../../../app/state/app_draft_store.dart';
import '../../../app/state/app_version_store.dart';
import '../data/workbench_ai_controller.dart';
import 'workbench_ai_review_dialog.dart';
import 'workbench_ai_revision_helpers.dart';

enum InlineAiPreset {
  polish('AI 润色', '润色选区的措辞和节奏，保留原意、视角和叙事声音。'),
  expand('AI 扩写', '补充动作、感官细节和必要衔接，沿用选区的情节和人物设定。'),
  tighten('AI 精简', '删去重复、赘语和空泛修饰，保留关键信息和语气。'),
  dialogue('AI 改对白', '让对白更自然，更符合人物关系和当下意图，保留剧情信息。');

  const InlineAiPreset(this.label, this.prompt);

  final String label;
  final String prompt;
}

Future<void> runInlineSelectionAiAction({
  required BuildContext context,
  required InlineAiPreset preset,
  required TextSelection selection,
  required AiRequestMetadata metadata,
  required AppDraftStore draftStore,
  required AppVersionStore versionStore,
  required AppAiHistoryStore historyStore,
  required WorkbenchAiController aiController,
  required VoidCallback onAccepted,
  String? correlationId,
}) async {
  final originalText = draftStore.snapshot.text;
  final sceneId = draftStore.activeProjectId;
  if (!selection.isValid ||
      selection.isCollapsed ||
      selection.end > originalText.length) {
    throw ArgumentError.value(selection, 'selection', '请选择一段正文。');
  }

  final blocks = await aiController.requestSelectionReviewBlocks(
    originalText,
    [
      WorkbenchAiSelectionDraft(
        start: selection.start,
        end: selection.end,
        prompt: preset.prompt,
      ),
    ],
    metadata,
    correlationId,
  );
  if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) return;
  if (draftStore.activeProjectId != sceneId ||
      draftStore.snapshot.text != originalText) {
    throw StateError('正文内容已变更，请重新生成选区建议。');
  }
  await showAiReviewDialog(
    context: context,
    reviewTitle: preset.label,
    historyPrompt: preset.prompt,
    blocks: blocks,
    metadata: metadata,
    continueMode: false,
    draftStore: draftStore,
    versionStore: versionStore,
    historyStore: historyStore,
    aiController: aiController,
    onAccepted: onAccepted,
    onBeforeAccept: () async {
      try {
        await versionStore.captureSnapshotAndPersist(
          label: 'AI 局部修改前恢复点',
          content: originalText,
          kind: VersionSnapshotKind.preAiBatch,
          force: true,
        );
      } catch (error) {
        return '改写前恢复点保存失败：$error';
      }
      return null;
    },
    correlationId: correlationId,
  );
}

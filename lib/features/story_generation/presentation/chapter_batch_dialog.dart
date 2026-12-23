import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/state/app_workspace_store.dart';
import '../../../app/state/story_generation_run_store.dart';
import '../../../app/state/story_generation_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_status_modal.dart';
import '../../../app/widgets/desktop_theme.dart';

abstract final class ChapterBatchDialogKeys {
  static const dialogKey = ValueKey<String>('chapter-batch-dialog');
  static const progressKey = ValueKey<String>('chapter-batch-progress');
  static const progressBarKey = ValueKey<String>('chapter-batch-progress-bar');
  static const activeItemKey = ValueKey<String>('chapter-batch-active-item');
  static const errorKey = ValueKey<String>('chapter-batch-error');
  static const backgroundButtonKey = ValueKey<String>(
    'chapter-batch-background',
  );
  static const closeButtonKey = ValueKey<String>('chapter-batch-close');
}

Future<void> showChapterBatchDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const _ChapterBatchDialog(),
);

String chapterBatchStatusLabel(ChapterBatchItemStatus status) =>
    switch (status) {
      ChapterBatchItemStatus.queued => '排队中',
      ChapterBatchItemStatus.running => '生成中',
      ChapterBatchItemStatus.completed => '已完成',
      ChapterBatchItemStatus.failed => '失败',
      ChapterBatchItemStatus.cancelled => '已取消',
    };

class _ChapterBatchDialog extends ConsumerStatefulWidget {
  const _ChapterBatchDialog();

  @override
  ConsumerState<_ChapterBatchDialog> createState() =>
      _ChapterBatchDialogState();
}

class _ChapterBatchDialogState extends ConsumerState<_ChapterBatchDialog> {
  final _selected = <String>{};
  String? _error;
  bool _submitting = false;

  Future<void> _start(Future<void> Function() action) async {
    if (_submitting) return;
    setState(() {
      _error = null;
      _submitting = true;
    });
    try {
      await action();
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = error is StateError ? error.message : error.toString();
        });
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspace = ref.watch(appWorkspaceStoreProvider);
    final store = ref.watch(storyGenerationRunStoreProvider);
    ref.watch(storyGenerationStoreProvider);
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final completed = store.completedBatchSceneIds;
    final job = store.batchJob;
    final items = {
      for (final item in job?.items ?? const <ChapterBatchItemState>[])
        item.chapterLabel: item,
    };
    final chapters = <String, List<SceneRecord>>{};
    for (final scene in workspace.scenes) {
      (chapters[scene.chapterOnlyLabel] ??= []).add(scene);
    }
    final available = {
      for (final entry in chapters.entries)
        entry.key: entry.value
            .where((scene) => !completed.contains(scene.id))
            .firstOrNull,
    };
    final selectedScenes = [
      for (final entry in available.entries)
        if (_selected.contains(entry.key) && entry.value != null)
          entry.value!.id,
    ];
    final busy = _submitting || store.isBatchRunning;
    final batchRunning = store.isCurrentProjectBatchRunning;
    final showSelection = !batchRunning;
    final jobItems = job?.items ?? const <ChapterBatchItemState>[];
    final total = jobItems.length;
    final completedCount = jobItems
        .where((item) => item.status == ChapterBatchItemStatus.completed)
        .length;
    final activeItem = jobItems
        .where((item) => item.status == ChapterBatchItemStatus.running)
        .firstOrNull;
    final showProgress = batchRunning || (job != null && total > 0);
    final progressValue = total == 0 ? null : completedCount / total;
    final currentChapter = activeItem != null
        ? '正在处理：${activeItem.chapterLabel}'
        : '正在准备批量生成…';

    return DesktopModalDialog(
      key: ChapterBatchDialogKeys.dialogKey,
      title: '多章批量生成',
      description: '按章节顺序生成并自动保存到正文；每章写入都会保留版本记录，不会覆盖已手动修改的正文。',
      width: 600,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showProgress) ...[
            Container(
              key: ChapterBatchDialogKeys.progressKey,
              width: double.infinity,
              padding: const EdgeInsets.all(AppDesignTokens.space12),
              decoration: BoxDecoration(
                color: palette.subtle,
                borderRadius: AppDesignTokens.borderRadiusMedium,
                border: Border.all(color: palette.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (batchRunning) ...[
                        SizedBox(
                          width: AppDesignTokens.iconSmall,
                          height: AppDesignTokens.iconSmall,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: palette.primary,
                          ),
                        ),
                        const SizedBox(width: AppDesignTokens.space8),
                      ],
                      Expanded(
                        child: Text(
                          batchRunning ? currentChapter : '上次批次进度',
                          key: ChapterBatchDialogKeys.activeItemKey,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: palette.foregroundPrimary,
                            fontWeight: AppDesignTokens.weightSemibold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: AppDesignTokens.space8),
                      Text(
                        '已完成 $completedCount / $total',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.secondaryText,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppDesignTokens.space8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      AppDesignTokens.radiusFull,
                    ),
                    child: LinearProgressIndicator(
                      key: ChapterBatchDialogKeys.progressBarKey,
                      value: progressValue,
                      minHeight: 6,
                      color: palette.primary,
                      backgroundColor: palette.border,
                    ),
                  ),
                  if (batchRunning) ...[
                    const SizedBox(height: AppDesignTokens.space8),
                    Text(
                      '点击“后台运行”或关闭窗口后，任务会继续在后台生成；可随时重新打开查看进度。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.secondaryText,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppDesignTokens.space12),
          ],
          if (_error case final error?) ...[
            Container(
              key: ChapterBatchDialogKeys.errorKey,
              width: double.infinity,
              padding: const EdgeInsets.all(AppDesignTokens.space12),
              decoration: BoxDecoration(
                color: palette.danger.withValues(alpha: 0.08),
                borderRadius: AppDesignTokens.borderRadiusMedium,
                border: Border.all(
                  color: palette.danger.withValues(alpha: 0.45),
                ),
              ),
              child: Text(
                error,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.danger,
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: AppDesignTokens.space12),
          ],
          if (showSelection) ...[
            Text(
              '选择要生成的章节',
              style: theme.textTheme.titleSmall?.copyWith(
                color: palette.foregroundPrimary,
                fontSize: AppDesignTokens.fontSizeBody,
              ),
            ),
            const SizedBox(height: AppDesignTokens.space4),
          ],
          for (final entry in chapters.entries)
            if (showSelection)
              CheckboxListTile(
                title: Text(entry.key),
                subtitle: _chapterDetail(
                  item: items[entry.key],
                  completed: available[entry.key] == null,
                ),
                value:
                    _selected.contains(entry.key) &&
                    available[entry.key] != null,
                onChanged: busy || available[entry.key] == null
                    ? null
                    : (selected) => setState(() {
                        if (selected == true) {
                          _selected.add(entry.key);
                        } else {
                          _selected.remove(entry.key);
                        }
                      }),
              )
            else if (items[entry.key] case final item?)
              ListTile(
                leading: _itemLeading(item),
                title: Text(entry.key),
                subtitle: _chapterDetail(item: item, completed: false),
              ),
          for (final item in items.values)
            if (!chapters.containsKey(item.chapterLabel))
              ListTile(
                leading: _itemLeading(item),
                title: Text(item.chapterLabel),
                subtitle: _chapterDetail(item: item, completed: false),
              ),
        ],
      ),
      actions: [
        TextButton(
          key: batchRunning
              ? ChapterBatchDialogKeys.backgroundButtonKey
              : ChapterBatchDialogKeys.closeButtonKey,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(batchRunning ? '后台运行' : '关闭'),
        ),
        if (batchRunning)
          OutlinedButton(
            onPressed: store.isBatchCancelling || _submitting
                ? null
                : () => _start(store.cancelBatchGeneration),
            child: Text(store.isBatchCancelling ? '正在取消' : '取消批次'),
          )
        else ...[
          if (job?.canResume == true)
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => _start(store.resumeBatchGeneration),
              child: const Text('续跑失败章节'),
            ),
          FilledButton(
            onPressed: busy || selectedScenes.isEmpty
                ? null
                : () =>
                      _start(() => store.startBatchGeneration(selectedScenes)),
            child: const Text('开始批量生成'),
          ),
        ],
      ],
    );
  }

  Widget? _itemLeading(ChapterBatchItemState item) {
    if (item.status != ChapterBatchItemStatus.running) return null;
    return SizedBox(
      width: 18,
      height: 18,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: desktopPalette(context).primary,
      ),
    );
  }

  Widget? _chapterDetail({
    required ChapterBatchItemState? item,
    required bool completed,
  }) {
    final palette = desktopPalette(context);
    if (completed) {
      return Text(
        '已完成 · 不可重复提交',
        style: TextStyle(color: palette.secondaryText),
      );
    }
    if (item == null) return null;
    if (item.status == ChapterBatchItemStatus.failed) {
      return Text(
        item.error == null ? '失败' : '失败 · ${item.error}',
        style: TextStyle(color: palette.danger),
      );
    }
    final status = chapterBatchStatusLabel(item.status);
    return Text(
      item.error == null ? status : '$status · ${item.error}',
      style: TextStyle(color: palette.secondaryText),
    );
  }
}

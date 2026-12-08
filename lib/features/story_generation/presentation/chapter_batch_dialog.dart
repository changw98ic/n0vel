import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/state/app_workspace_store.dart';
import '../../../app/state/story_generation_run_store.dart';
import '../../../app/state/story_generation_store.dart';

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
    final showSelection = !store.isCurrentProjectBatchRunning;
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('多章批量生成'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('按章节顺序生成并自动保存到正文；每章写入都会保留版本记录，不会覆盖已手动修改的正文。'),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final entry in chapters.entries)
                    if (showSelection)
                      CheckboxListTile(
                        title: Text(entry.key),
                        subtitle: _chapterDetail(
                          items[entry.key],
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
                        title: Text(entry.key),
                        subtitle: _chapterDetail(item, completed: false),
                      ),
                  for (final item in items.values)
                    if (!chapters.containsKey(item.chapterLabel))
                      ListTile(
                        title: Text(item.chapterLabel),
                        subtitle: _chapterDetail(item, completed: false),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
        if (store.isCurrentProjectBatchRunning)
          OutlinedButton(
            onPressed: store.isBatchCancelling
                ? null
                : store.cancelBatchGeneration,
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

  Widget? _chapterDetail(
    ChapterBatchItemState? item, {
    required bool completed,
  }) {
    if (completed) return const Text('已完成 · 不可重复提交');
    if (item == null) return null;
    final status = chapterBatchStatusLabel(item.status);
    return Text(item.error == null ? status : '$status · ${item.error}');
  }
}

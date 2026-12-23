import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/navigation/app_navigator.dart';
import '../../../app/state/app_workspace_store.dart';
import '../../../app/state/story_generation_run_store.dart';
import '../../../app/widgets/app_empty_state.dart';
import '../../../app/widgets/app_scrollbar.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../story_generation/presentation/chapter_batch_dialog.dart';
import 'scene_management_dialogs.dart';
import 'scene_management_widgets.dart';

export 'scene_management_dialogs.dart';
export 'scene_management_widgets.dart';

class SceneManagementPage extends ConsumerStatefulWidget {
  const SceneManagementPage({super.key});

  static const newSceneButtonKey = ValueKey<String>('scene-management-new');
  static const goWriteButtonKey = ValueKey<String>('scene-management-go-write');
  static const renameSceneButtonKey = ValueKey<String>(
    'scene-management-rename',
  );
  static const deleteSceneButtonKey = ValueKey<String>(
    'scene-management-delete',
  );
  static const moveSceneUpButtonKey = ValueKey<String>(
    'scene-management-move-up',
  );
  static const moveSceneDownButtonKey = ValueKey<String>(
    'scene-management-move-down',
  );
  static const chapterLabelButtonKey = ValueKey<String>(
    'scene-management-chapter-label',
  );
  static const sceneSummaryButtonKey = ValueKey<String>(
    'scene-management-scene-summary',
  );
  static const sceneTitleFieldKey = ValueKey<String>(
    'scene-management-title-field',
  );
  static const chapterLabelFieldKey = ValueKey<String>(
    'scene-management-chapter-label-field',
  );
  static const volumeFieldKey = ValueKey<String>(
    'scene-management-volume-field',
  );
  static const customVolumeFieldKey = ValueKey<String>(
    'scene-management-custom-volume-field',
  );
  static const sceneSummaryFieldKey = ValueKey<String>(
    'scene-management-scene-summary-field',
  );
  static const rainyDockKey = ValueKey<String>('scene-management-rainy-dock');
  static const chapterHeaderKey = ValueKey<String>(
    'scene-management-chapter-header',
  );

  @override
  ConsumerState<SceneManagementPage> createState() =>
      _SceneManagementPageState();
}

class _SceneManagementPageState extends ConsumerState<SceneManagementPage> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _listScrollController = ScrollController();
  final ScrollController _detailScrollController = ScrollController();
  final ScrollController _actionsScrollController = ScrollController();

  @override
  void dispose() {
    _searchController.dispose();
    _listScrollController.dispose();
    _detailScrollController.dispose();
    _actionsScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final store = ref.watch(appWorkspaceStoreProvider).projectSceneFacade;
    final scenes = _visibleScenes(store.scenes);
    final groupedScenes = _groupScenesByChapter(scenes);
    final currentScene = store.currentScene;
    final chapterCount = store.scenes
        .map((scene) => scene.chapterOnlyLabel)
        .toSet()
        .length;
    final sceneCount = store.scenes.length;
    final batchAvailable = ref
        .watch(serviceRegistryProvider)
        .isRegistered<StoryGenerationRunStore>();

    return DesktopShellFrame(
      header: DesktopHeaderBar(
        title: '大纲规划',
        subtitle: '共 $chapterCount 章 · $sceneCount 个场景 · 按卷章排布主线与本场目标',
        showBackButton: true,
        actions: [
          if (batchAvailable)
            Tooltip(
              message: '多章批量生成',
              child: OutlinedButton.icon(
                onPressed: () => showChapterBatchDialog(context),
                icon: const Icon(Icons.playlist_play, size: 16),
                label: const Text('多章批量生成'),
              ),
            ),
          OutlinedButton.icon(
            key: SceneManagementPage.newSceneButtonKey,
            onPressed: () async {
              final scene = store.currentScene;
              final draftText = await ref
                  .read(appDraftStoreProvider)
                  .readTextForScope(store.currentSceneScopeId);
              if (!context.mounted) return;
              final reusePlaceholder = draftText.trim().isEmpty;
              final result = await showNewSceneDialog(
                context,
                volumeOptions: store.availableVolumeTitles,
                initialVolume: scene.volumeTitle,
                matchOutlineCandidates: store.matchOutlineCandidatesForTitle,
                validateNewScene:
                    (title, volumeTitle, associateOutline, outlineNodeId) =>
                        store.findNewSceneLocationConflict(
                          title: title,
                          volumeTitle: volumeTitle,
                          associateOutline: associateOutline,
                          outlineNodeId: outlineNodeId,
                          reusePlaceholder: reusePlaceholder,
                        ),
                autofocus: true,
                fieldKey: SceneManagementPage.sceneTitleFieldKey,
              );
              if (result == null) return;
              store.createScene(
                result.title,
                volumeTitle: result.volumeTitle,
                matchOutline: result.associateOutline,
                pinMatchedOutline: result.pinOutline,
                reusePlaceholder: reusePlaceholder,
                outlineNodeId: result.outlineNodeId,
              );
              if (!context.mounted) return;
              await AppNavigator.push(context, AppRoutes.workbench);
            },
            icon: const Icon(Icons.add, size: 16),
            label: const Text('新建章节'),
          ),
          Tooltip(
            message: '去写作',
            child: FilledButton.icon(
              key: SceneManagementPage.goWriteButtonKey,
              onPressed: () => AppNavigator.push(context, AppRoutes.workbench),
              icon: const Icon(Icons.edit_note_outlined, size: 16),
              label: const Text('去写作'),
            ),
          ),
        ],
      ),
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(width: 16),
          SizedBox(
            width: 220,
            child: Container(
              decoration: appPanelDecoration(context),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DesktopSearchField(
                    controller: _searchController,
                    hintText: '搜索场景',
                    onChanged: (_) => setState(() {}),
                    width: double.infinity,
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: scenes.isEmpty
                        ? const AppEmptyState(
                            title: '没有匹配的场景',
                            message: '换个关键词，或新建章节。',
                          )
                        : AppPremiumScrollbar(
                            controller: _listScrollController,
                            child: ListView.separated(
                              controller: _listScrollController,
                              itemCount: groupedScenes.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 16),
                              itemBuilder: (context, index) {
                                final group = groupedScenes[index];
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      group.chapterLabel,
                                      key: index == 0
                                          ? SceneManagementPage.chapterHeaderKey
                                          : null,
                                      style: theme.textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      '本章共 ${group.scenes.length} 个场景',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                    const SizedBox(height: 8),
                                    for (final scene in group.scenes) ...[
                                      SceneListButton(
                                        key: scene.id == 'scene-03-rainy-dock'
                                            ? SceneManagementPage.rainyDockKey
                                            : null,
                                        label: _sceneDisplayLabel(scene),
                                        selected: scene.id == currentScene.id,
                                        onPressed: () {
                                          store.updateCurrentScene(
                                            sceneId: scene.id,
                                            recentLocation:
                                                scene.displayLocation,
                                          );
                                        },
                                      ),
                                      const SizedBox(height: 8),
                                    ],
                                  ],
                                );
                              },
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Container(
              decoration: appPanelDecoration(context),
              padding: const EdgeInsets.all(16),
              child: AppPremiumScrollbar(
                controller: _detailScrollController,
                child: SingleChildScrollView(
                  controller: _detailScrollController,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 4,
                            height: 18,
                            decoration: BoxDecoration(
                              color: appImpastoVermilion,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _sceneDisplayLabel(currentScene),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: palette.canvas,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: palette.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  '本场目标与推进要点',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: palette.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Spacer(),
                                TextButton(
                                  onPressed: () => showSummaryDialog(
                                    context,
                                    initialValue: currentScene.summary,
                                    onConfirm: store.updateCurrentSceneSummary,
                                    fieldKey: SceneManagementPage
                                        .sceneSummaryFieldKey,
                                  ),
                                  child: Text(
                                    currentScene.summary.trim().isEmpty
                                        ? '添加目标'
                                        : '编辑',
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              currentScene.summary.trim().isEmpty
                                  ? '写下本场要推进的核心冲突或转折，进入写作台后可在右侧「上下文」的「设定与目标」中查看。'
                                  : currentScene.summary.trim(),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: currentScene.summary.trim().isEmpty
                                    ? palette.tertiaryText
                                    : palette.foregroundPrimary,
                                height: 1.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      SceneDetailField(
                        label: '场景标题',
                        value: currentScene.title,
                      ),
                      const SizedBox(height: 12),
                      SceneDetailField(
                        label: '所属分卷与位置',
                        value: _sceneVolumeAndLocation(currentScene),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          SizedBox(
            width: 220,
            child: Container(
              decoration: appPanelDecoration(context),
              padding: const EdgeInsets.all(16),
              child: AppPremiumScrollbar(
                controller: _actionsScrollController,
                child: SingleChildScrollView(
                  controller: _actionsScrollController,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('排布与操作', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(36),
                        ),
                        key: SceneManagementPage.renameSceneButtonKey,
                        onPressed: () => showSceneDialog(
                          context,
                          title: '重命名章节',
                          initialValue: currentScene.title,
                          onConfirm: store.renameCurrentScene,
                          fieldKey: SceneManagementPage.sceneTitleFieldKey,
                        ),
                        child: const Text('重命名章节'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(36),
                        ),
                        key: SceneManagementPage.chapterLabelButtonKey,
                        onPressed: () => showChapterDialog(
                          context,
                          initialValue: chapterLabelOnly(
                            currentScene.chapterLabel,
                          ),
                          initialVolume: currentScene.volumeTitle,
                          volumeOptions: store.availableVolumeTitles,
                          validateLocation: (chapterLabel, volumeTitle) =>
                              store.findSceneLocationConflict(
                                sceneId: currentScene.id,
                                chapterLabel: chapterLabel,
                                volumeTitle: volumeTitle,
                              ),
                          onConfirm: (result) =>
                              store.updateCurrentSceneLocation(
                                chapterLabel: result.chapterLabel,
                                volumeTitle: result.volumeTitle,
                              ),
                          fieldKey: SceneManagementPage.chapterLabelFieldKey,
                          volumeFieldKey: SceneManagementPage.volumeFieldKey,
                          customVolumeFieldKey:
                              SceneManagementPage.customVolumeFieldKey,
                        ),
                        child: const Text('编辑分卷与章节标签'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(36),
                        ),
                        key: SceneManagementPage.sceneSummaryButtonKey,
                        onPressed: () => showSummaryDialog(
                          context,
                          initialValue: currentScene.summary,
                          onConfirm: store.updateCurrentSceneSummary,
                          fieldKey: SceneManagementPage.sceneSummaryFieldKey,
                        ),
                        child: const Text('编辑章节摘要'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(36),
                        ),
                        key: SceneManagementPage.moveSceneUpButtonKey,
                        onPressed: store.moveCurrentSceneUp,
                        child: const Text('上移章节'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(36),
                        ),
                        key: SceneManagementPage.moveSceneDownButtonKey,
                        onPressed: store.moveCurrentSceneDown,
                        child: const Text('下移章节'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(36),
                        ),
                        key: SceneManagementPage.deleteSceneButtonKey,
                        onPressed: store.canDeleteCurrentScene
                            ? () => confirmDeleteScene(
                                context,
                                sceneTitle: _sceneDisplayLabel(currentScene),
                                onConfirm: store.deleteCurrentScene,
                              )
                            : null,
                        child: const Text('删除章节'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      statusBar: DesktopStatusStrip(
        leftText: '当前项目共 $chapterCount 章 · $sceneCount 个场景',
        rightText: currentScene.chapterOnlyLabel,
      ),
    );
  }

  String _sceneDisplayLabel(SceneRecord scene) {
    final volume = scene.volumeTitle.trim();
    return volume.isEmpty
        ? scene.displayLocation
        : '$volume · ${scene.displayLocation}';
  }

  String _sceneVolumeAndLocation(SceneRecord scene) {
    final volume = scene.volumeTitle.trim();
    return volume.isEmpty
        ? scene.displayChapterLabel
        : '$volume · ${scene.displayChapterLabel}';
  }

  List<SceneRecord> _visibleScenes(List<SceneRecord> scenes) {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) {
      return scenes;
    }
    return scenes
        .where((scene) {
          final haystack =
              '${scene.chapterLabel} ${scene.chapterOnlyLabel} ${scene.volumeTitle} ${scene.title} ${scene.summary}'
                  .toLowerCase();
          return haystack.contains(query);
        })
        .toList(growable: false);
  }

  List<SceneChapterGroup> _groupScenesByChapter(List<SceneRecord> scenes) {
    final orderedLabels = <String>[];
    final grouped = <String, List<SceneRecord>>{};
    for (final scene in scenes) {
      final chapterLabel = scene.chapterOnlyLabel;
      if (!grouped.containsKey(chapterLabel)) {
        orderedLabels.add(chapterLabel);
        grouped[chapterLabel] = <SceneRecord>[];
      }
      grouped[chapterLabel]!.add(scene);
    }
    return [
      for (final chapterLabel in orderedLabels)
        SceneChapterGroup(
          chapterLabel: chapterLabel,
          scenes: grouped[chapterLabel]!,
        ),
    ];
  }
}

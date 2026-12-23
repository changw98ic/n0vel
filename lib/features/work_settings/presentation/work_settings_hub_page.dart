import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/navigation/app_navigator.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../workbench/editor/workbench_word_counter.dart';
import 'work_settings_hub_components.dart';

class WorkSettingsHubPage extends ConsumerStatefulWidget {
  const WorkSettingsHubPage({super.key});

  static const goWriteButtonKey = ValueKey<String>(
    'work-settings-go-write-button',
  );

  @override
  ConsumerState<WorkSettingsHubPage> createState() =>
      _WorkSettingsHubPageState();
}

class _WorkSettingsHubPageState extends ConsumerState<WorkSettingsHubPage> {
  late ScrollController _sidebarScrollController;
  late ScrollController _mainScrollController;

  @override
  void initState() {
    super.initState();
    _sidebarScrollController = ScrollController();
    _mainScrollController = ScrollController();
  }

  @override
  void dispose() {
    _sidebarScrollController.dispose();
    _mainScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final workspaceStore = ref.watch(appWorkspaceStoreProvider);
    final draftStore = ref.watch(appDraftStoreProvider);
    final merged = Listenable.merge([workspaceStore, draftStore]);

    return ListenableBuilder(
      listenable: merged,
      builder: (context, _) {
        final projectTitle =
            workspaceStore.currentProjectOrNull?.title.trim() ?? '';
        final draftText = draftStore.snapshot.text;
        final draftState = draftText.trim().isNotEmpty
            ? '当前章正文已有 ${countEffectiveWords(draftText)} 字'
            : '正文尚未生成';
        final statusText =
            '${projectTitle.isEmpty ? '未选择项目' : projectTitle} · $draftState';

        return DesktopShellFrame(
          header: DesktopHeaderBar(
            tabs: const ['书架', '作品资料', '编辑'],
            activeTabIndex: 1,
            onTabChanged: (i) async {
              if (i == 0) {
                final canNavigate = await AppNavTabs.confirmIfBlocked(context);
                if (!context.mounted || !canNavigate) return;
                Navigator.of(context).popUntil((route) => route.isFirst);
              } else if (i == 2) {
                final canNavigate = await AppNavTabs.confirmIfBlocked(context);
                if (!context.mounted || !canNavigate) return;
                Navigator.of(context).popUntil((route) => route.isFirst);
                AppNavigator.push(context, AppRoutes.workbench);
              }
            },
            actions: [
              OutlinedButton.icon(
                onPressed: () =>
                    AppNavigator.push(context, AppRoutes.importExport),
                icon: const Icon(Icons.import_export_outlined, size: 16),
                label: const Text('导出与备份'),
              ),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final theme = Theme.of(context);
              final palette = desktopPalette(context);

              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDesignTokens.space24,
                  vertical: AppDesignTokens.space20,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Left: Book Dossier & Readiness Guide
                    SizedBox(
                      width: 320,
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: appPanelDecoration(context),
                        child: ScrollConfiguration(
                          behavior: ScrollConfiguration.of(context).copyWith(
                            dragDevices: {
                              PointerDeviceKind.touch,
                              PointerDeviceKind.mouse,
                              PointerDeviceKind.trackpad,
                            },
                          ),
                          child: Scrollbar(
                            controller: _sidebarScrollController,
                            thumbVisibility: true,
                            child: SingleChildScrollView(
                              controller: _sidebarScrollController,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 4,
                                        height: 18,
                                        decoration: BoxDecoration(
                                          color: palette.primary,
                                          borderRadius: BorderRadius.circular(
                                            2,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          workspaceStore
                                                  .currentProjectOrNull
                                                  ?.title ??
                                              '作品档案',
                                          style: theme.textTheme.titleMedium
                                              ?.copyWith(
                                                fontWeight:
                                                    AppDesignTokens.weightBold,
                                                color:
                                                    palette.foregroundPrimary,
                                              ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if ((workspaceStore
                                              .currentProjectOrNull
                                              ?.genre ??
                                          '')
                                      .trim()
                                      .isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      workspaceStore.currentProjectOrNull!.genre
                                          .trim(),
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(
                                            color: palette.secondaryText,
                                          ),
                                    ),
                                  ],
                                  if ((workspaceStore
                                              .currentProjectOrNull
                                              ?.summary ??
                                          '')
                                      .trim()
                                      .isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    Text(
                                      workspaceStore
                                          .currentProjectOrNull!
                                          .summary
                                          .trim(),
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: palette.secondaryText,
                                            height: 1.55,
                                          ),
                                    ),
                                  ],
                                  const SizedBox(height: 18),
                                  Text(
                                    '创作准备度引导',
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: palette.primary,
                                          fontWeight:
                                              AppDesignTokens.weightSemibold,
                                        ),
                                  ),
                                  const SizedBox(height: 10),
                                  for (final step in [
                                    (
                                      label:
                                          '1. 大纲规划（${workspaceStore.scenes.length} 章）',
                                      done: workspaceStore.scenes.any(
                                        (s) => s.summary.trim().isNotEmpty,
                                      ),
                                      route: AppRoutes.scenes,
                                    ),
                                    (
                                      label:
                                          '2. 人物库（${workspaceStore.characters.length} 位）',
                                      done:
                                          workspaceStore.characters.isNotEmpty,
                                      route: AppRoutes.characters,
                                    ),
                                    (
                                      label:
                                          '3. 世界观（${workspaceStore.worldNodes.length} 条）',
                                      done:
                                          workspaceStore.worldNodes.isNotEmpty,
                                      route: AppRoutes.worldbuilding,
                                    ),
                                    (
                                      label: '4. 文风设置',
                                      done: workspaceStore.styleIntensity > 0,
                                      route: AppRoutes.style,
                                    ),
                                  ])
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: InkWell(
                                        borderRadius:
                                            AppDesignTokens.borderRadiusSmall,
                                        onTap: () => AppNavigator.push(
                                          context,
                                          step.route,
                                        ),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 9,
                                          ),
                                          decoration: BoxDecoration(
                                            color: palette.canvas,
                                            borderRadius: AppDesignTokens
                                                .borderRadiusSmall,
                                            border: Border.all(
                                              color: palette.border,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                step.done
                                                    ? Icons.check_circle
                                                    : Icons
                                                          .radio_button_unchecked,
                                                size: 15,
                                                color: step.done
                                                    ? palette.success
                                                    : palette.tertiaryText,
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  step.label,
                                                  style: theme
                                                      .textTheme
                                                      .bodySmall
                                                      ?.copyWith(
                                                        color: palette
                                                            .foregroundPrimary,
                                                      ),
                                                ),
                                              ),
                                              Icon(
                                                Icons.chevron_right,
                                                size: 15,
                                                color: palette.tertiaryText,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 12),
                                  SizedBox(
                                    width: double.infinity,
                                    child: FilledButton.icon(
                                      key: WorkSettingsHubPage.goWriteButtonKey,
                                      onPressed: () => AppNavigator.push(
                                        context,
                                        AppRoutes.workbench,
                                      ),
                                      icon: const Icon(
                                        Icons.edit_note,
                                        size: 16,
                                      ),
                                      label: const Text('去写作'),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    statusText,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: palette.tertiaryText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 24),
                    // Right: Main content (paper card)
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(24),
                        decoration: appPanelDecoration(context),
                        child: ScrollConfiguration(
                          behavior: ScrollConfiguration.of(context).copyWith(
                            dragDevices: {
                              PointerDeviceKind.touch,
                              PointerDeviceKind.mouse,
                              PointerDeviceKind.trackpad,
                            },
                          ),
                          child: Scrollbar(
                            controller: _mainScrollController,
                            thumbVisibility: true,
                            child: SingleChildScrollView(
                              controller: _mainScrollController,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        '核心设定与大纲',
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                              color: palette.primary,
                                            ),
                                      ),
                                      Row(
                                        children: [
                                          TextButton.icon(
                                            icon: const Icon(
                                              Icons.people_outline,
                                              size: 16,
                                            ),
                                            label: const Text(
                                              '人物库',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                            onPressed: () => AppNavigator.push(
                                              context,
                                              AppRoutes.characters,
                                            ),
                                          ),
                                          TextButton.icon(
                                            icon: const Icon(
                                              Icons.public_outlined,
                                              size: 16,
                                            ),
                                            label: const Text(
                                              '世界观',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                            onPressed: () => AppNavigator.push(
                                              context,
                                              AppRoutes.worldbuilding,
                                            ),
                                          ),
                                          TextButton.icon(
                                            icon: const Icon(
                                              Icons.auto_stories_outlined,
                                              size: 16,
                                            ),
                                            label: const Text(
                                              '文风设置',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                            onPressed: () => AppNavigator.push(
                                              context,
                                              AppRoutes.style,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 20),
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.group_outlined,
                                        size: 18,
                                        color: palette.primary,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '核心出场角色',
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.bold,
                                              color: palette.primary,
                                            ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  workspaceStore.characters.isEmpty
                                      ? Container(
                                          height: 100,
                                          alignment: Alignment.center,
                                          child: Text(
                                            '人物库暂无角色，点击右上角人物库添加',
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color: palette.tertiaryText,
                                                ),
                                          ),
                                        )
                                      : SizedBox(
                                          height: 140,
                                          child: PremiumHorizontalScrollView(
                                            builder: (context, controller) =>
                                                ListView.separated(
                                                  controller: controller,
                                                  scrollDirection:
                                                      Axis.horizontal,
                                                  itemCount: workspaceStore
                                                      .characters
                                                      .length,
                                                  separatorBuilder:
                                                      (context, index) =>
                                                          const SizedBox(
                                                            width: 12,
                                                          ),
                                                  itemBuilder: (context, index) {
                                                    final char = workspaceStore
                                                        .characters[index];
                                                    final initial =
                                                        char.name.isNotEmpty
                                                        ? char.name.substring(
                                                            0,
                                                            1,
                                                          )
                                                        : '?';
                                                    return WorkSettingsCharacterCard(
                                                      name: char.name,
                                                      role: char.role,
                                                      avatarInitial: initial,
                                                      onTap: () =>
                                                          AppNavigator.push(
                                                            context,
                                                            AppRoutes
                                                                .characters,
                                                            arguments: char.id,
                                                          ),
                                                    );
                                                  },
                                                ),
                                          ),
                                        ),
                                  const SizedBox(height: 24),
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.auto_stories_outlined,
                                        size: 18,
                                        color: palette.primary,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '正文章节预览',
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.bold,
                                              color: palette.primary,
                                            ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  workspaceStore.scenes.isEmpty
                                      ? Container(
                                          height: 160,
                                          alignment: Alignment.center,
                                          child: Text(
                                            '正文暂无章节，请前往编辑新建第一章',
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color: palette.tertiaryText,
                                                ),
                                          ),
                                        )
                                      : SizedBox(
                                          height: 190,
                                          child: PremiumHorizontalScrollView(
                                            builder: (context, controller) =>
                                                ListView.separated(
                                                  controller: controller,
                                                  scrollDirection:
                                                      Axis.horizontal,
                                                  itemCount: workspaceStore
                                                      .scenes
                                                      .length,
                                                  separatorBuilder:
                                                      (context, index) =>
                                                          const SizedBox(
                                                            width: 12,
                                                          ),
                                                  itemBuilder: (context, index) {
                                                    final scene = workspaceStore
                                                        .scenes[index];
                                                    return WorkSettingsChapterCard(
                                                      title: scene.title,
                                                      location: scene
                                                          .displayChapterLabel,
                                                      summary: scene.summary,
                                                      onTap: () {
                                                        workspaceStore
                                                            .updateCurrentScene(
                                                              sceneId: scene.id,
                                                              recentLocation: scene
                                                                  .displayLocation,
                                                            );
                                                        AppNavigator.push(
                                                          context,
                                                          AppRoutes.workbench,
                                                        );
                                                      },
                                                    );
                                                  },
                                                ),
                                          ),
                                        ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

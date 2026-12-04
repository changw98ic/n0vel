import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/llm/pi/pi_sidecar_client.dart';
import '../../../app/navigation/app_navigator.dart';
import '../../../app/state/app_settings_store.dart';
import '../../../app/state/app_workspace_store.dart';
import '../../../app/widgets/app_empty_state.dart';
import '../../../app/widgets/app_list_filter.dart';
import '../../../app/widgets/app_scrollbar.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../../app/theme/app_design_tokens.dart';
import 'new_work_wizard_dialog.dart';
import 'project_list_components.dart';
import '../../workbench/presentation/workbench_onboarding_tour.dart';

enum ProjectListUiState {
  ready,
  empty,
  searchNoResults,
  databaseReadFailed,
  importFailed,
  deleteConfirm,
}

class ProjectListPage extends ConsumerStatefulWidget {
  const ProjectListPage({super.key, this.uiState = ProjectListUiState.ready});

  static const newProjectButtonKey = ValueKey<String>(
    'project-list-new-project-button',
  );
  static const quickDraftButtonKey = ValueKey<String>(
    'project-list-quick-draft-button',
  );
  static const searchFieldKey = ValueKey<String>('project-list-search-field');
  static const projectNameFieldKey = ValueKey<String>(
    'project-list-name-field',
  );
  static const startupDiscoveryCardKey = ValueKey<String>(
    'project-list-startup-discovery-card',
  );

  final ProjectListUiState uiState;

  @override
  ConsumerState<ProjectListPage> createState() => _ProjectListPageState();
}

class _ProjectListPageState extends ConsumerState<ProjectListPage> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _gridScrollController = ScrollController();
  int _sortIndex = 0;
  int _filterIndex = 0;
  int _headerTabIndex = 0;
  bool _deletingProject = false;

  static const _headerTabs = ['书架', '最近编辑'];

  static const _sortOptions = <AppListSortOption<ProjectRecord>>[
    AppListSortOption(label: '打开时间', compare: _compareByRecent),
    AppListSortOption(label: '按标题', compare: _compareByTitle),
    AppListSortOption(label: '按类型', compare: _compareByGenre),
  ];

  static int _compareByRecent(ProjectRecord a, ProjectRecord b) =>
      b.lastOpenedAtMs.compareTo(a.lastOpenedAtMs);

  static int _compareByTitle(ProjectRecord a, ProjectRecord b) =>
      a.title.compareTo(b.title);

  static int _compareByGenre(ProjectRecord a, ProjectRecord b) =>
      a.genre.compareTo(b.genre);

  List<AppListFilterOption<ProjectRecord>> _filterOptions(
    BuildContext context,
  ) {
    final now = DateTime.now().millisecondsSinceEpoch;
    const dayMs = 24 * 60 * 60 * 1000;
    return [
      AppListFilterOption<ProjectRecord>(label: '全部作品', test: (_) => true),
      AppListFilterOption<ProjectRecord>(
        label: '最近打开',
        test: (p) => now - p.lastOpenedAtMs < dayMs,
      ),
      AppListFilterOption<ProjectRecord>(
        label: '进行中',
        test: (p) => p.lastOpenedAtMs > 0,
      ),
    ];
  }

  @override
  void dispose() {
    _searchController.dispose();
    _gridScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.uiState == ProjectListUiState.databaseReadFailed) {
      return _buildDatabaseFailureShell(context);
    }
    final allProjects = _projects(context);
    final projects = _visibleProjects(allProjects);
    final settingsStore = ref.watch(appSettingsStoreProvider);
    final discoveryState = settingsStore.startupDiscoveryState;
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(minHeight: 56),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDesignTokens.space24,
                    vertical: AppDesignTokens.space8,
                  ),
                  decoration: BoxDecoration(
                    color: palette.canvas,
                    border: Border(bottom: BorderSide(color: palette.border)),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final compact = constraints.maxWidth < 560;
                      return Row(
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
                          Text(
                            'n0vel',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: AppDesignTokens.weightBold,
                              letterSpacing: 0.4,
                            ),
                          ),
                          if (!compact && allProjects.isNotEmpty) ...[
                            const SizedBox(width: 16),
                            FilledButton.icon(
                              key: ProjectListPage.newProjectButtonKey,
                              onPressed: _createProject,
                              icon: const Icon(Icons.add, size: 16),
                              label: const Text('新建作品'),
                            ),
                            const SizedBox(width: 6),
                            OutlinedButton(
                              onPressed: () => AppNavigator.push(
                                context,
                                AppRoutes.importExport,
                              ),
                              child: const Text('导入'),
                            ),
                          ],
                          const Spacer(),
                          if (compact && allProjects.isNotEmpty) ...[
                            FilledButton(
                              key: ProjectListPage.newProjectButtonKey,
                              onPressed: _createProject,
                              child: const Text('新建'),
                            ),
                            const SizedBox(width: 4),
                          ],
                          if (allProjects.isNotEmpty) ...[
                            AppListSortDropdown<ProjectRecord>(
                              options: _sortOptions,
                              selectedIndex: _sortIndex,
                              onChanged: (i) => setState(() => _sortIndex = i),
                            ),
                            const SizedBox(width: 4),
                          ],
                          IconButton(
                            tooltip: '新手教程',
                            visualDensity: VisualDensity.compact,
                            onPressed: _openOnboardingGuide,
                            icon: const Icon(Icons.help_outline, size: 18),
                          ),
                          IconButton(
                            tooltip: '设置与 AI 连接',
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                AppNavigator.push(context, AppRoutes.settings),
                            icon: const Icon(Icons.tune_outlined, size: 18),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                Expanded(child: _buildBody(context, allProjects, projects)),
              ],
            ),
            if (discoveryState.isVisible)
              Positioned(
                right: 24,
                bottom: 24,
                child: _buildStartupDiscoveryCard(
                  context: context,
                  palette: palette,
                  theme: theme,
                  state: discoveryState,
                  onDismiss: settingsStore.dismissStartupDiscoveryBanner,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStartupDiscoveryCard({
    required BuildContext context,
    required DesktopPalette palette,
    required ThemeData theme,
    required AcpStartupDiscoveryState state,
    required VoidCallback onDismiss,
  }) {
    final isProbing = state.phase == AcpStartupDiscoveryPhase.probing;
    final isConfigured = state.phase == AcpStartupDiscoveryPhase.configured;
    final title = switch (state.phase) {
      AcpStartupDiscoveryPhase.probing => '正在自动探测本地 AI Agent',
      AcpStartupDiscoveryPhase.configured =>
        '已自动配置 ${state.selectedAgent?.label ?? '本地 Agent'}',
      AcpStartupDiscoveryPhase.notFound => '未发现可用的本地 AI Agent',
      AcpStartupDiscoveryPhase.idle => '',
    };
    final subtitle = switch (state.phase) {
      AcpStartupDiscoveryPhase.probing =>
        state.currentAgent == null
            ? '正在按顺序探测已登录的本地 Agent…'
            : '正在探测 ${state.currentAgent!.label}（${state.checkedAgents.length}/${AcpAgent.values.length}）…',
      AcpStartupDiscoveryPhase.configured =>
        '已检测到登录状态并验证通过，已直接为你配置完成，无需手动填写密钥。',
      AcpStartupDiscoveryPhase.notFound =>
        '已按顺序探测 ${AcpAgent.values.length} 个本地 Agent，未找到已登录的可用模型，请手动配置 AI 连接。',
      AcpStartupDiscoveryPhase.idle => '',
    };
    return Material(
      key: ProjectListPage.startupDiscoveryCardKey,
      color: Colors.transparent,
      child: Container(
        width: 360,
        padding: const EdgeInsets.all(AppDesignTokens.space16),
        decoration: BoxDecoration(
          color: palette.elevated,
          borderRadius: AppDesignTokens.borderRadiusLarge,
          border: Border.all(color: palette.borderStrong),
          boxShadow: [
            BoxShadow(
              color: palette.shadowBase.withValues(alpha: 0.14),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (isProbing)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: appImpastoVermilion,
                    ),
                  )
                else
                  Icon(
                    isConfigured
                        ? Icons.check_circle_outline
                        : Icons.info_outline,
                    size: 18,
                    color: isConfigured ? palette.success : appImpastoVermilion,
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: AppDesignTokens.weightBold,
                    ),
                  ),
                ),
                if (!isProbing)
                  IconButton(
                    tooltip: '关闭提示',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints.tightFor(
                      width: 28,
                      height: 28,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: onDismiss,
                    icon: Icon(
                      Icons.close,
                      size: 16,
                      color: palette.secondaryText,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.secondaryText,
                height: 1.45,
              ),
            ),
            if (isProbing) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final agent in AcpAgent.values)
                    _buildProbeAgentChip(
                      theme: theme,
                      palette: palette,
                      agent: agent,
                      isCurrent: state.currentAgent == agent,
                      isChecked:
                          state.checkedAgents.contains(agent) &&
                          state.currentAgent != agent,
                    ),
                ],
              ),
            ] else ...[
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (isConfigured) ...[
                    TextButton(
                      onPressed: () {
                        onDismiss();
                        AppNavigator.push(context, AppRoutes.settings);
                      },
                      child: const Text('查看设置'),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      onPressed: onDismiss,
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('知道了'),
                    ),
                  ] else ...[
                    TextButton(onPressed: onDismiss, child: const Text('稍后')),
                    const SizedBox(width: 6),
                    FilledButton(
                      onPressed: () {
                        onDismiss();
                        AppNavigator.push(context, AppRoutes.settings);
                      },
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('去手动配置'),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildProbeAgentChip({
    required ThemeData theme,
    required DesktopPalette palette,
    required AcpAgent agent,
    required bool isCurrent,
    required bool isChecked,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: isCurrent
            ? appImpastoVermilion.withValues(alpha: 0.14)
            : palette.subtle,
        borderRadius: AppDesignTokens.borderRadiusSmall,
        border: Border.all(
          color: isCurrent ? appImpastoVermilion : palette.border,
        ),
      ),
      child: Text(
        agent.label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: isCurrent
              ? appImpastoVermilion
              : isChecked
              ? palette.tertiaryText
              : palette.secondaryText,
          fontWeight: isCurrent
              ? AppDesignTokens.weightSemibold
              : AppDesignTokens.weightRegular,
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    List<ProjectRecord> allProjects,
    List<ProjectRecord> projects,
  ) {
    final palette = desktopPalette(context);
    if (widget.uiState == ProjectListUiState.empty ||
        (allProjects.isEmpty && _searchController.text.trim().isEmpty)) {
      return _buildEmptyShelfState(context);
    }
    final noSearchResults =
        widget.uiState == ProjectListUiState.searchNoResults ||
        projects.isEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final horizontal = constraints.maxWidth < 600 ? 20.0 : 56.0;
            final searchWidth = (constraints.maxWidth - horizontal * 2 - 110)
                .clamp(160.0, 300.0);
            return Padding(
              padding: EdgeInsets.fromLTRB(horizontal, 28, horizontal, 0),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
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
                      Text(
                        '我的书架',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: palette.foregroundPrimary,
                              fontWeight: AppDesignTokens.weightBold,
                            ),
                      ),
                    ],
                  ),
                  SizedBox(
                    width: searchWidth,
                    height: 40,
                    child: TextField(
                      key: ProjectListPage.searchFieldKey,
                      controller: _searchController,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: '搜索作品',
                        hintStyle: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(color: palette.tertiaryText),
                        prefixIcon: Icon(
                          Icons.search,
                          size: 16,
                          color: palette.tertiaryText,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                        ),
                        filled: true,
                        fillColor: palette.elevated,
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            AppDesignTokens.radiusLarge,
                          ),
                          borderSide: BorderSide(color: palette.borderStrong),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            AppDesignTokens.radiusLarge,
                          ),
                          borderSide: BorderSide(color: palette.primary),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        if (noSearchResults)
          Expanded(child: _buildSearchNoResultsState(context))
        else ...[
          if (widget.uiState == ProjectListUiState.importFailed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 56),
              child: ProjectInlineNoticeCard(
                title: '导入失败',
                message: '工程包结构不完整，当前书架内容未受影响，可修正包后重试。',
                accent: palette.danger,
              ),
            ),
          if (widget.uiState == ProjectListUiState.deleteConfirm)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 56),
              child: ProjectInlineNoticeCard(
                title: '删除确认',
                message: '这会移除本地书架中的项目记录，不会删除你手动导出的工程包。',
                accent: palette.danger,
              ),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                const crossAxisSpacing = 16.0;
                const mainAxisSpacing = 16.0;
                final horizontalPadding = constraints.maxWidth < 600
                    ? 20.0
                    : 56.0;
                final columns = (constraints.maxWidth / 280).floor().clamp(
                  1,
                  6,
                );
                final availableWidth =
                    constraints.maxWidth - horizontalPadding * 2;
                final cardWidth =
                    (availableWidth - crossAxisSpacing * (columns - 1)) /
                    columns;
                const cardHeight = 320.0;
                final aspectRatio = cardWidth / cardHeight;
                return AppPremiumScrollbar(
                  controller: _gridScrollController,
                  child: GridView.builder(
                    controller: _gridScrollController,
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      16,
                      horizontalPadding,
                      20,
                    ),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      childAspectRatio: aspectRatio,
                      crossAxisSpacing: crossAxisSpacing,
                      mainAxisSpacing: mainAxisSpacing,
                    ),
                    itemCount: projects.length,
                    itemBuilder: (context, index) => ProjectShelfCard(
                      project: projects[index],
                      onTap: () => _openEditor(context, projects[index]),
                      onSecondaryTap: (offset) => _showCardContextMenu(
                        context,
                        projects[index],
                        offset,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  void _showCardContextMenu(
    BuildContext context,
    ProjectRecord project,
    Offset position,
  ) {
    final palette = desktopPalette(context);
    showMenu(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx + 1,
        position.dy + 1,
      ),
      items: <PopupMenuEntry<dynamic>>[
        PopupMenuItem(
          onTap: () => _openEditor(context, project),
          child: const Text('打开作品'),
        ),
        PopupMenuItem(
          onTap: () => _openWorkSettings(context, project),
          child: const Text('作品设定'),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          onTap: () => _confirmDeleteProject(context, project),
          child: Text('删除', style: TextStyle(color: palette.danger)),
        ),
      ],
    );
  }

  Widget _buildDatabaseFailureShell(BuildContext context) {
    final theme = Theme.of(context);
    return DesktopShellFrame(
      header: DesktopHeaderBar(
        tabs: _headerTabs,
        activeTabIndex: _headerTabIndex,
        onTabChanged: (i) {
          setState(() {
            _headerTabIndex = i;
            if (i == 1) {
              _filterIndex = 1;
            } else if (i == 2) {
              _filterIndex = 2;
            } else {
              _filterIndex = 0;
            }
          });
        },
      ),
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 400),
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('书架未加载', style: theme.textTheme.headlineSmall),
              const SizedBox(height: 12),
              Text(
                '本地数据库读取失败，请重试。',
                style: theme.textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pushReplacement(
                  MaterialPageRoute<void>(
                    builder: (_) => const ProjectListPage(),
                  ),
                ),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      ),
      statusBar: const DesktopStatusStrip(
        leftText: '数据库读取失败',
        rightText: '等待恢复本地索引',
      ),
    );
  }

  Widget _buildSearchNoResultsState(BuildContext context) {
    return AppEmptyState(
      style: AppEmptyStateStyle.prominent,
      title: '没有匹配的作品',
      message: '换个关键词试试，或直接新建一个作品。',
      actions: [
        FilledButton(
          onPressed: () => setState(() => _searchController.clear()),
          child: const Text('清空搜索'),
        ),
        OutlinedButton(onPressed: _createProject, child: const Text('新建作品')),
      ],
    );
  }

  Widget _buildEmptyShelfState(BuildContext context) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = constraints.maxWidth < 600 ? 20.0 : 56.0;
        return Align(
          alignment: Alignment.topLeft,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(horizontal, 36, horizontal, 40),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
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
                      Text(
                        '开始写作',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: palette.foregroundPrimary,
                          fontWeight: AppDesignTokens.weightBold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  InkWell(
                    key: ProjectListPage.newProjectButtonKey,
                    borderRadius: AppDesignTokens.borderRadiusLarge,
                    onTap: _createProject,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: palette.surfaceInverse,
                        borderRadius: AppDesignTokens.borderRadiusLarge,
                        border: Border.all(color: palette.borderStrong),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.auto_stories_outlined,
                            size: 22,
                            color: appImpastoVermilion,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '新建作品',
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: palette.foregroundInverse,
                              fontWeight: AppDesignTokens.weightBold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '完整规划大纲与设定，或只建一份草稿直接开写 →',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: palette.foregroundInverse.withValues(
                                alpha: 0.82,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.start,
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _openOnboardingGuide,
                        icon: const Icon(Icons.school_outlined, size: 16),
                        label: const Text('新手教程'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () =>
                            AppNavigator.push(context, AppRoutes.importExport),
                        icon: const Icon(Icons.file_upload_outlined, size: 16),
                        label: const Text('导入作品'),
                      ),
                      TextButton.icon(
                        onPressed: () =>
                            AppNavigator.push(context, AppRoutes.settings),
                        icon: const Icon(Icons.tune_outlined, size: 16),
                        label: const Text('AI 设置'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _openOnboardingGuide() {
    showBookshelfOnboardingDialog(context, onCreateWork: _createProject);
  }

  Future<void> _confirmDeleteProject(
    BuildContext context,
    ProjectRecord project,
  ) async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierLabel: '关闭',
      builder: (dialogContext) {
        return DesktopModalDialog(
          title: '确认删除作品',
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProjectDialogField(
                label: '删除对象',
                child: Text(
                  project.title,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              const SizedBox(height: 12),
              ProjectDialogField(
                label: '删除说明',
                child: Text(
                  '删除后将移除本地数据库中的作品记录和相关索引，但不会删除你手动导出的工程包。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
    if (shouldDelete != true || !context.mounted) return;
    if (_deletingProject) return;
    setState(() => _deletingProject = true);
    final result = await ref
        .read(appWorkspaceStoreProvider)
        .deleteProjectAndWait(project);
    if (!context.mounted) return;
    setState(() => _deletingProject = false);
    if (!result.succeeded && result.status == DeleteProjectStatus.failed) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('删除失败：${result.error}')));
    }
  }

  void _openEditor(BuildContext context, ProjectRecord project) {
    ref.read(appWorkspaceStoreProvider).openProject(project.id);
    AppNavigator.push(context, AppRoutes.workbench);
  }

  void _openWorkSettings(BuildContext context, ProjectRecord project) {
    ref.read(appWorkspaceStoreProvider).openProject(project.id);
    AppNavigator.push(context, AppRoutes.workSettingsHub);
  }

  Future<void> _createProject() async {
    final registry = ref.read(serviceRegistryProvider);
    final piClient = registry.isRegistered<PiSidecarClient>()
        ? registry.resolve<PiSidecarClient>()
        : null;
    final result = await showNewWorkWizardDialog(
      context: context,
      settingsStore: ref.read(appSettingsStoreProvider),
      piSidecarClient: piClient,
      titleFieldKey: ProjectListPage.projectNameFieldKey,
    );
    if (result == null || !mounted) return;
    final store = ref.read(appWorkspaceStoreProvider);
    final project = store.createProject(
      projectName: result.title,
      genre: result.genre,
      summary: result.summary,
    );
    for (final scene in result.scenes) {
      store.createScene(
        scene.title,
        chapterLabel: scene.chapterLabel,
        summary: scene.summary,
        selectNewScene: false,
      );
    }
    if (store.scenes.isNotEmpty) {
      final firstScene = store.scenes.first;
      store.updateCurrentScene(
        sceneId: firstScene.id,
        recentLocation: firstScene.displayLocation,
      );
    }
    for (final c in result.characters) {
      final created = store.createCharacter();
      store.updateCharacter(
        characterId: created.id,
        name: c.name,
        role: c.role,
        summary: c.summary,
      );
    }
    for (final w in result.worldNodes) {
      final created = store.createWorldNode();
      if (created != null) {
        store.updateWorldNode(
          nodeId: created.id,
          title: w.title,
          type: w.type,
          summary: w.summary,
        );
      }
    }
    setState(() {
      _searchController.clear();
    });
    if (!mounted) return;
    _openEditor(context, project);
  }

  List<ProjectRecord> _visibleProjects(List<ProjectRecord> projects) {
    return applyListFilter(
      items: projects,
      searchQuery: _searchController.text.trim(),
      searchExtractor: (p) =>
          '${p.title} ${p.genre} ${p.tag} ${p.summary} ${p.displayRecentLocation}',
      activeFilter: _filterOptions(context)[_filterIndex],
      activeSort: _sortOptions[_sortIndex],
    );
  }

  List<ProjectRecord> _projects(BuildContext context) =>
      ref.watch(appWorkspaceStoreProvider).projects;
}

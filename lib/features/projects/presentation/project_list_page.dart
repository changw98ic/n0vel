import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/navigation/app_navigator.dart';
import '../../../app/state/app_settings_store.dart';
import '../../../app/state/app_workspace_store.dart';
import '../../../app/widgets/app_empty_state.dart';
import '../../../app/widgets/app_list_filter.dart';
import '../../../app/widgets/app_scrollbar.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../style/data/style_calibrator.dart';
import '../data/book_discussion_store.dart';
import 'new_work_wizard_dialog.dart';
import 'project_list_components.dart';
import '../../workbench/presentation/workbench_onboarding_tour.dart';

enum _BookStart { draft, conversation }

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
  bool _autoOnboardingTriggered = false;
  Timer? _discoveryAutoDismissTimer;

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
    _discoveryAutoDismissTimer?.cancel();
    _searchController.dispose();
    _gridScrollController.dispose();
    super.dispose();
  }

  void _maybeShowFirstLaunchOnboarding(AppSettingsStore settingsStore) {
    if (_autoOnboardingTriggered ||
        !settingsStore.isReady ||
        settingsStore.snapshot.onboardingCompleted) {
      return;
    }
    _autoOnboardingTriggered = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _openOnboardingGuide();
    });
  }

  void _scheduleAutoDismissIfConfigured(
    AppSettingsStore settingsStore,
    AcpStartupDiscoveryState discoveryState,
  ) {
    if (discoveryState.phase == AcpStartupDiscoveryPhase.configured &&
        !discoveryState.dismissed) {
      _discoveryAutoDismissTimer ??= Timer(const Duration(seconds: 4), () {
        _discoveryAutoDismissTimer = null;
        if (mounted) {
          settingsStore.dismissStartupDiscoveryBanner();
        }
      });
    } else {
      _discoveryAutoDismissTimer?.cancel();
      _discoveryAutoDismissTimer = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.uiState == ProjectListUiState.databaseReadFailed) {
      return _buildDatabaseFailureShell(context);
    }
    final allProjects = _projects(context);
    final projects = _visibleProjects(allProjects);
    final showShelfActions =
        allProjects.isNotEmpty && widget.uiState != ProjectListUiState.empty;
    final settingsStore = ref.watch(appSettingsStoreProvider);
    final discoveryState = settingsStore.startupDiscoveryState;
    _maybeShowFirstLaunchOnboarding(settingsStore);
    _scheduleAutoDismissIfConfigured(settingsStore, discoveryState);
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
                      final toolbar = Row(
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
                          if (!compact && showShelfActions) ...[
                            const SizedBox(width: 16),
                            _buildNewProjectButton(),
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
                          if (showShelfActions) ...[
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
                      if (!compact || !showShelfActions) return toolbar;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          toolbar,
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _buildNewProjectButton(),
                              OutlinedButton(
                                onPressed: () => AppNavigator.push(
                                  context,
                                  AppRoutes.importExport,
                                ),
                                child: const Text('导入'),
                              ),
                            ],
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
      AcpStartupDiscoveryPhase.probing =>
        state.currentAgent == null
            ? '正在自动探测本地 AI 工具…'
            : '正在探测 ${state.currentAgent!.label}（${state.checkedAgents.length}/${AcpAgent.values.length}）',
      AcpStartupDiscoveryPhase.configured =>
        '已自动配置 ${state.selectedAgent?.label ?? '本地 AI 工具'}',
      AcpStartupDiscoveryPhase.notFound => '未发现可用的本地 AI 工具',
      AcpStartupDiscoveryPhase.idle => '',
    };
    return Material(
      key: ProjectListPage.startupDiscoveryCardKey,
      color: Colors.transparent,
      child: Container(
        width: 340,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: palette.elevated,
          borderRadius: AppDesignTokens.borderRadiusMedium,
          border: Border.all(color: palette.borderStrong),
          boxShadow: [
            BoxShadow(
              color: palette.shadowBase.withValues(alpha: 0.12),
              blurRadius: 14,
              offset: const Offset(0, 4),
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
                    width: 15,
                    height: 15,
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
                    size: 16,
                    color: isConfigured ? palette.success : appImpastoVermilion,
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.foregroundPrimary,
                      fontWeight: AppDesignTokens.weightSemibold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isConfigured)
                  TextButton(
                    onPressed: () {
                      onDismiss();
                      AppNavigator.push(context, AppRoutes.settings);
                    },
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text('查看'),
                  ),
                if (!isProbing)
                  IconButton(
                    tooltip: '关闭提示',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints.tightFor(
                      width: 24,
                      height: 24,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: onDismiss,
                    icon: Icon(
                      Icons.close,
                      size: 15,
                      color: palette.secondaryText,
                    ),
                  ),
              ],
            ),
            if (isProbing) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: state.checkedAgents.isEmpty
                      ? null
                      : state.checkedAgents.length / AcpAgent.values.length,
                  minHeight: 2.5,
                  color: appImpastoVermilion,
                  backgroundColor: palette.border,
                ),
              ),
            ] else if (!isConfigured) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '未找到本地 AI 工具，请手动配置',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: palette.secondaryText,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      onDismiss();
                      AppNavigator.push(context, AppRoutes.settings);
                    },
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                    ),
                    child: const Text('去手动配置'),
                  ),
                ],
              ),
            ],
          ],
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
          child: const Text('作品资料'),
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
      message: '换个关键词试试。',
      actions: [
        FilledButton(
          onPressed: () => setState(() => _searchController.clear()),
          child: const Text('清空搜索'),
        ),
      ],
    );
  }

  Widget _buildNewProjectButton() => FilledButton.icon(
    key: ProjectListPage.newProjectButtonKey,
    onPressed: _chooseBookStart,
    icon: const Icon(Icons.add, size: 16),
    label: const Text('新建作品'),
  );

  Future<void> _chooseBookStart() async {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    final choice = await showDialog<_BookStart>(
      context: context,
      barrierLabel: '关闭',
      builder: (dialogContext) => DesktopModalDialog(
        title: '新建作品',
        width: 520,
        description: '选择你想要的开书方式：',
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildShelfActionCard(
              palette: palette,
              theme: theme,
              icon: Icons.auto_stories_outlined,
              title: '构建完整作品',
              subtitle: '和 AI 一起规划梗概、人物、世界观与章节大纲，或继续上次讨论',
              primary: true,
              minHeight: 96,
              compact: true,
              onTap: () =>
                  Navigator.pop(dialogContext, _BookStart.conversation),
            ),
            const SizedBox(height: 12),
            _buildShelfActionCard(
              key: ProjectListPage.quickDraftButtonKey,
              palette: palette,
              theme: theme,
              icon: Icons.edit_note_outlined,
              title: '先写草稿',
              subtitle: '跳过前期规划，直接进入稿纸写下第一句，后续随时补全设定',
              primary: false,
              minHeight: 96,
              compact: true,
              onTap: () => Navigator.pop(dialogContext, _BookStart.draft),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case _BookStart.draft:
        _createDraft();
      case _BookStart.conversation:
        await _createProject();
    }
  }

  Widget _buildEmptyShelfState(BuildContext context) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = constraints.maxWidth < 600 ? 20.0 : 56.0;
        final twoCol = constraints.maxWidth >= 720;
        final newWorkCard = _buildShelfActionCard(
          key: ProjectListPage.newProjectButtonKey,
          palette: palette,
          theme: theme,
          icon: Icons.auto_stories_outlined,
          title: '新建作品',
          subtitle: '构建完整作品大纲与设定，或先写一份草稿直接开写 →',
          primary: true,
          minHeight: 184,
          onTap: _chooseBookStart,
        );
        final importCard = _buildShelfActionCard(
          palette: palette,
          theme: theme,
          icon: Icons.file_upload_outlined,
          title: '导入作品',
          subtitle: '导入 .zip 压缩包、文件夹或 .md / .txt 文稿，继续已有创作',
          primary: false,
          minHeight: 108,
          compact: true,
          onTap: () => AppNavigator.push(context, AppRoutes.importExport),
        );
        final settingsCard = _buildShelfActionCard(
          palette: palette,
          theme: theme,
          icon: Icons.tune_outlined,
          title: 'AI 设置',
          subtitle: '连接本地 AI 工具或填入自有密钥，开启续写与改稿',
          primary: false,
          minHeight: 108,
          compact: true,
          onTap: () => AppNavigator.push(context, AppRoutes.settings),
        );
        return Align(
          alignment: Alignment.topLeft,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(horizontal, 40, horizontal, 48),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 4,
                        height: 20,
                        decoration: BoxDecoration(
                          color: appImpastoVermilion,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '开始写作',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: palette.foregroundPrimary,
                          fontWeight: AppDesignTokens.weightBold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SizedBox(width: double.infinity, child: newWorkCard),
                  const SizedBox(height: 16),
                  if (twoCol)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: importCard),
                        const SizedBox(width: 16),
                        Expanded(child: settingsCard),
                      ],
                    )
                  else ...[
                    importCard,
                    const SizedBox(height: 12),
                    settingsCard,
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildShelfActionCard({
    Key? key,
    required DesktopPalette palette,
    required ThemeData theme,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool primary,
    required double minHeight,
    required VoidCallback onTap,
    bool compact = false,
  }) {
    final bg = primary ? palette.surfaceInverse : palette.elevated;
    final fg = primary ? palette.foregroundInverse : palette.foregroundPrimary;
    final subFg = primary
        ? palette.foregroundInverse.withValues(alpha: 0.78)
        : palette.secondaryText;
    return Material(
      color: bg,
      borderRadius: AppDesignTokens.borderRadiusLarge,
      child: InkWell(
        key: key,
        borderRadius: AppDesignTokens.borderRadiusLarge,
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: minHeight),
          padding: EdgeInsets.all(compact ? 20 : 28),
          decoration: BoxDecoration(
            borderRadius: AppDesignTokens.borderRadiusLarge,
            border: Border.all(
              color: primary ? palette.borderStrong : palette.border,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(
                icon,
                size: compact ? 22 : 28,
                color: primary ? appImpastoVermilion : palette.primary,
              ),
              SizedBox(height: compact ? 12 : 20),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style:
                        (compact
                                ? theme.textTheme.titleMedium
                                : theme.textTheme.headlineSmall)
                            ?.copyWith(
                              color: fg,
                              fontWeight: AppDesignTokens.weightBold,
                            ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: subFg,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openOnboardingGuide() {
    showOnboardingCarouselDialog(
      context,
      onFinished: () => unawaited(
        ref.read(appSettingsStoreProvider).setOnboardingCompleted(true),
      ),
    );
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
                  '删除后将移除本地数据库中的作品记录和相关索引，但不会删除你手动导出的本地文稿文件。',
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

  void _createDraft() {
    final now = DateTime.now();
    final month = now.month.toString().padLeft(2, '0');
    final day = now.day.toString().padLeft(2, '0');
    final store = ref.read(appWorkspaceStoreProvider);
    store.createProject(projectName: '草稿 $month-$day', genre: '草稿');
    _searchController.clear();
    AppNavigator.push(context, AppRoutes.workbench);
  }

  static const _discussionProjectPrefix = 'project-discussion-';

  Future<void> _createProject() async {
    final discussions = ref
        .read(serviceRegistryProvider)
        .resolve<BookDiscussionStore>();
    final store = ref.read(appWorkspaceStoreProvider);
    final createdDiscussionIds = {
      for (final project in store.projects)
        if (project.id.startsWith(_discussionProjectPrefix))
          project.id.substring(_discussionProjectPrefix.length),
    };
    // The app may have stopped between saving a book and deleting its discussion.
    if (createdDiscussionIds.isNotEmpty) {
      try {
        final completed = discussions
            .ids()
            .where(createdDiscussionIds.contains)
            .toList();
        if (completed.isNotEmpty) {
          await store.saveCurrentWorkspace();
          for (final id in completed) {
            await discussions.remove(id);
          }
        }
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('已建作品的讨论记录清理失败：$error')));
        }
      }
      if (!mounted) return;
    }
    final confirmed = await showNewWorkWizardDialog(
      context: context,
      settingsStore: ref.read(appSettingsStoreProvider),
      discussions: discussions,
      createdDiscussionIds: createdDiscussionIds,
    );
    if (confirmed == null || !mounted) return;
    final projectId = '$_discussionProjectPrefix${confirmed.discussionId}';
    _createPlannedBook(store, projectId, confirmed.proposal);
    try {
      await store.flushPersistence();
      await discussions.remove(confirmed.discussionId);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('开书保存未完成，可从讨论列表继续：$error')));
      }
      return;
    }
    if (!mounted) return;
    _searchController.clear();
    await AppNavigator.push(context, AppRoutes.workbench);
  }

  void _createPlannedBook(
    AppWorkspaceStore store,
    String projectId,
    NewWorkCreationResult result,
  ) {
    store.createProject(
      projectId: projectId,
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
    store.saveCustomStyleProfile(
      buildInitialStyleProfile(
        title: result.title,
        genre: result.genre,
        summary: result.summary,
      ),
      workflowMessage: '已根据开书方案创建初始文风档案。',
    );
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

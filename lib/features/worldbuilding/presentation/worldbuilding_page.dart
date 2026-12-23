import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/navigation/app_navigator.dart';
import '../../../app/state/app_workspace_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/app_dialog.dart';
import '../../../app/widgets/app_empty_state.dart';
import '../../../app/widgets/app_list_filter.dart';
import '../../../app/widgets/app_scrollbar.dart';
import '../../../app/widgets/desktop_shell.dart';
import 'worldbuilding_components.dart';

enum WorldbuildingUiState { ready, empty, filterNoResults, missingType }

class WorldbuildingPage extends ConsumerStatefulWidget {
  const WorldbuildingPage({
    super.key,
    this.uiState = WorldbuildingUiState.ready,
  });

  static const newNodeButtonKey = ValueKey<String>('worldbuilding-new-node');
  static const searchFieldKey = ValueKey<String>('worldbuilding-search');
  static const stormNodeKey = ValueKey<String>('worldbuilding-storm-node');
  static const titleFieldKey = ValueKey<String>('worldbuilding-title-field');
  static const locationFieldKey = ValueKey<String>(
    'worldbuilding-location-field',
  );
  static const typeFieldKey = ValueKey<String>('worldbuilding-type-field');
  static const detailFieldKey = ValueKey<String>('worldbuilding-detail-field');
  static const summaryFieldKey = ValueKey<String>(
    'worldbuilding-summary-field',
  );
  static const deleteButtonKey = ValueKey<String>(
    'worldbuilding-delete-button',
  );
  static const treePanelKey = ValueKey<String>('worldbuilding-tree-panel');
  static const detailPanelKey = ValueKey<String>('worldbuilding-detail-panel');
  static const rulesPanelKey = ValueKey<String>('worldbuilding-rules-panel');
  static const addRuleButtonKey = ValueKey<String>('worldbuilding-add-rule');
  static const clearSearchButtonKey = ValueKey<String>(
    'worldbuilding-clear-search',
  );
  static const addLinkedSceneButtonKey = ValueKey<String>(
    'worldbuilding-add-linked-scene',
  );
  static const sceneSearchFieldKey = ValueKey<String>(
    'worldbuilding-scene-search',
  );
  static const confirmAddScenesButtonKey = ValueKey<String>(
    'worldbuilding-confirm-add-scenes',
  );

  static ValueKey<String> linkedSceneChipKey(String sceneId) =>
      ValueKey<String>('worldbuilding-linked-scene-$sceneId');
  static ValueKey<String> unlinkSceneButtonKey(String sceneId) =>
      ValueKey<String>('worldbuilding-unlink-scene-$sceneId');
  static ValueKey<String> sceneOptionKey(String sceneId) =>
      ValueKey<String>('worldbuilding-scene-option-$sceneId');

  final WorldbuildingUiState uiState;

  @override
  ConsumerState<WorldbuildingPage> createState() => _WorldbuildingPageState();
}

class _WorldbuildingPageState extends ConsumerState<WorldbuildingPage> {
  String? _selectedNodeId;
  int _sortIndex = 0;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _treeScrollController = ScrollController();
  final ScrollController _detailScrollController = ScrollController();
  final ScrollController _rulesScrollController = ScrollController();

  static const _sortOptions = <AppListSortOption<WorldNodeRecord>>[
    AppListSortOption(label: '按名称', compare: _compareByTitle),
    AppListSortOption(label: '按区域', compare: _compareByLocation),
    AppListSortOption(label: '按类型', compare: _compareByType),
  ];

  static int _compareByTitle(WorldNodeRecord a, WorldNodeRecord b) =>
      a.title.compareTo(b.title);

  static int _compareByLocation(WorldNodeRecord a, WorldNodeRecord b) =>
      a.location.compareTo(b.location);

  static int _compareByType(WorldNodeRecord a, WorldNodeRecord b) =>
      a.type.compareTo(b.type);

  @override
  void dispose() {
    _searchController.dispose();
    _treeScrollController.dispose();
    _detailScrollController.dispose();
    _rulesScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final workspace = ref.watch(appWorkspaceStoreProvider);
    final resources = workspace.resourceLibraryFacade;
    final projectScenes = workspace.projectSceneFacade;
    final nodes = resources.worldNodes;
    final visibleNodes = _visibleNodes(nodes);
    final current = _resolveSelectedNode(visibleNodes);
    final body = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDesignTokens.space24,
        vertical: AppDesignTokens.space20,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 260,
            child: Container(
              key: WorldbuildingPage.treePanelKey,
              decoration: appPanelDecoration(context, color: palette.sidebar),
              padding: const EdgeInsets.all(18),
              child: _buildTree(theme, nodes, visibleNodes, current),
            ),
          ),
          const SizedBox(width: 24),
          Expanded(
            child: Container(
              key: WorldbuildingPage.detailPanelKey,
              decoration: appPanelDecoration(context, color: palette.surface),
              padding: const EdgeInsets.all(20),
              child: _buildDetail(theme, resources, projectScenes, current),
            ),
          ),
          const SizedBox(width: 24),
          SizedBox(
            width: 320,
            child: Container(
              key: WorldbuildingPage.rulesPanelKey,
              decoration: appPanelDecoration(context, color: palette.surface),
              padding: const EdgeInsets.all(20),
              child: _buildRules(theme, resources, projectScenes, current),
            ),
          ),
        ],
      ),
    );
    return DesktopShellFrame(
      header: DesktopHeaderBar(
        showBackButton: true,
        tabs: const ['书架', '作品资料', '编辑'],
        activeTabIndex: 1,
        onTabChanged: (i) async {
          final canNavigate = await AppNavTabs.confirmIfBlocked(context);
          if (!canNavigate || !context.mounted) return;
          Navigator.of(context).popUntil((route) => route.isFirst);
          if (i == 1) {
            AppNavigator.push(context, AppRoutes.workSettingsHub);
          } else if (i == 2) {
            AppNavigator.push(context, AppRoutes.workbench);
          }
        },
        actions: [
          DesignActionButton(
            key: WorldbuildingPage.newNodeButtonKey,
            icon: Icons.add,
            label: '新增设定',
            onPressed: () => _createNode(resources),
          ),
        ],
      ),
      body: body,
    );
  }

  Widget _buildTree(
    ThemeData theme,
    List<WorldNodeRecord> nodes,
    List<WorldNodeRecord> visibleNodes,
    WorldNodeRecord? current,
  ) {
    final forcedEmpty = widget.uiState == WorldbuildingUiState.empty;
    final filterNoResults = _showFilterNoResults(visibleNodes);
    final noNodes = nodes.isEmpty && _searchController.text.trim().isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('设定资料', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        DesktopSearchField(
          fieldKey: WorldbuildingPage.searchFieldKey,
          controller: _searchController,
          hintText: '搜索设定名称、区域或类型',
          onChanged: (_) => setState(() {}),
          width: double.infinity,
        ),
        const SizedBox(height: 8),
        AppListSortDropdown<WorldNodeRecord>(
          options: _sortOptions,
          selectedIndex: _sortIndex,
          onChanged: (i) => setState(() => _sortIndex = i),
        ),
        const SizedBox(height: 12),
        if (forcedEmpty || noNodes)
          const Expanded(
            child: AppEmptyState(
              title: '还没有设定资料',
              message: '点击右上角“新增设定”创建第一条资料。',
            ),
          )
        else if (filterNoResults || visibleNodes.isEmpty)
          Expanded(
            child: AppEmptyState(
              title: '没有匹配的设定',
              message: '换个关键词试试，或清空搜索。',
              actions: [
                OutlinedButton(
                  key: WorldbuildingPage.clearSearchButtonKey,
                  onPressed: () => setState(() {
                    _searchController.clear();
                  }),
                  child: const Text('清空搜索'),
                ),
              ],
            ),
          )
        else
          Expanded(
            child: AppPremiumScrollbar(
              controller: _treeScrollController,
              child: SingleChildScrollView(
                controller: _treeScrollController,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final node in visibleNodes) ...[
                      WorldbuildingListButton(
                        buttonKey: node.title == '码头风暴'
                            ? WorldbuildingPage.stormNodeKey
                            : null,
                        label: node.title,
                        selected: current?.id == node.id,
                        onPressed: () => setState(() {
                          _selectedNodeId = node.id;
                        }),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildDetail(
    ThemeData theme,
    WorkspaceResourceLibraryFacade store,
    WorkspaceProjectSceneFacade projectScenes,
    WorldNodeRecord? current,
  ) {
    if (widget.uiState == WorldbuildingUiState.empty) {
      return _buildCreateFirstNodeState(store);
    }
    if (widget.uiState == WorldbuildingUiState.missingType) {
      return AppPremiumScrollbar(
        controller: _detailScrollController,
        child: SingleChildScrollView(
          controller: _detailScrollController,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('设定详情', style: theme.textTheme.titleMedium),
              const SizedBox(height: 12),
              const WorldbuildingStateCard(
                title: '缺少必填类型',
                message: '当前素材尚未指定类型，因此本轮暂不写入世界观索引，也不会同步规则引用。',
              ),
              if (current != null) ...[
                const SizedBox(height: 12),
                _buildNodeFields(store, current),
              ],
            ],
          ),
        ),
      );
    }

    if (current == null) {
      if (store.worldNodes.isEmpty &&
          _searchController.text.trim().isEmpty &&
          widget.uiState != WorldbuildingUiState.filterNoResults) {
        return _buildCreateFirstNodeState(store);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('设定详情', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          Expanded(
            child: Center(
              child: Text(
                '从左侧列表选择一个设定查看详情。',
                style: theme.textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      );
    }

    final palette = desktopPalette(context);
    final groupNote = _outlineGroupNoteFor(store.worldNodes, current);
    return AppPremiumScrollbar(
      controller: _detailScrollController,
      child: SingleChildScrollView(
        controller: _detailScrollController,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('设定详情', style: theme.textTheme.titleMedium),
                ),
                IconButton(
                  key: WorldbuildingPage.deleteButtonKey,
                  onPressed: () => _confirmDeleteNode(
                    context,
                    store,
                    projectScenes,
                    current,
                  ),
                  tooltip: '删除设定',
                  color: palette.danger,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildNodeFields(store, current),
            if (groupNote != null) ...[
              const SizedBox(height: 12),
              WorldbuildingInfoBlock(title: '所属分组说明', message: groupNote),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCreateFirstNodeState(WorkspaceResourceLibraryFacade store) {
    return AppEmptyState(
      style: AppEmptyStateStyle.prominent,
      title: '创建第一个设定',
      message: '先建立地点、组织或关键物件，再补规则与关联场景。',
      actions: [
        FilledButton(
          onPressed: () => _createNode(store),
          child: const Text('新建设定'),
        ),
      ],
    );
  }

  String? _outlineGroupNoteFor(
    List<WorldNodeRecord> nodes,
    WorldNodeRecord current,
  ) {
    if (current.type.trim() != '细纲') return null;
    final summary = current.summary.replaceAll('\r\n', '\n');
    final groupMatch = RegExp(
      r'^- 分组：(.+)$',
      multiLine: true,
    ).firstMatch(summary);
    final groupPath = groupMatch?.group(1)?.trim();
    if (groupPath != null && groupPath.isNotEmpty) {
      final matched =
          nodes.where((node) {
            if (node.type.trim() != '细纲分组') return false;
            final title = node.title.trim();
            if (title.isEmpty) return false;
            return title == groupPath || groupPath.startsWith('$title / ');
          }).toList()..sort(
            (a, b) => a.title.trim().length.compareTo(b.title.trim().length),
          );
      final notes = <String>[];
      for (final node in matched) {
        final note = node.summary.trim();
        if (note.isNotEmpty && !notes.contains(note)) notes.add(note);
      }
      if (notes.isNotEmpty) return notes.join('\n\n');
    }
    final legacyMatch = RegExp(r'- 分组说明：([\s\S]+)$').firstMatch(summary);
    final legacyNote = legacyMatch?.group(1)?.trim() ?? '';
    return legacyNote.isEmpty ? null : legacyNote;
  }

  List<WorldNodeRecord> _visibleNodes(List<WorldNodeRecord> nodes) {
    return applyListFilter(
      items: nodes,
      searchQuery: _searchController.text.trim(),
      searchExtractor: (n) => '${n.title} ${n.location} ${n.type} ${n.summary}',
      activeSort: _sortOptions[_sortIndex],
    );
  }

  WorldNodeRecord? _resolveSelectedNode(List<WorldNodeRecord> visibleNodes) {
    if (visibleNodes.isEmpty) {
      return null;
    }
    if (_selectedNodeId != null) {
      final match = visibleNodes.cast<WorldNodeRecord?>().firstWhere(
        (n) => n?.id == _selectedNodeId,
        orElse: () => null,
      );
      if (match != null) {
        return match;
      }
    }
    return visibleNodes.first;
  }

  void _createNode(WorkspaceResourceLibraryFacade store) {
    setState(() {
      store.createWorldNode();
      _selectedNodeId = store.worldNodes.first.id;
      _searchController.clear();
    });
  }

  void _appendRulePrompt(
    WorkspaceResourceLibraryFacade store,
    WorldNodeRecord current,
  ) {
    final nextRule = current.ruleSummary.trim().isEmpty
        ? '新增规则：'
        : '${current.ruleSummary.trim()}\n新增规则：';
    setState(() {
      store.updateWorldNode(nodeId: current.id, ruleSummary: nextRule);
      ref.read(appSceneContextStoreProvider).syncContext();
    });
  }

  List<SceneRecord> _linkedScenes(
    WorkspaceProjectSceneFacade projectScenes,
    WorldNodeRecord node,
  ) {
    final scenesById = <String, SceneRecord>{
      for (final scene in projectScenes.scenes) scene.id: scene,
    };
    final result = <SceneRecord>[];
    for (final sceneId in node.linkedSceneIds) {
      final scene = scenesById[sceneId];
      if (scene != null) {
        result.add(scene);
      }
    }
    return result;
  }

  void _setSceneLinked(
    WorkspaceResourceLibraryFacade store,
    WorldNodeRecord node,
    String sceneId, {
    required bool linked,
  }) {
    store.setWorldNodeSceneLinked(
      nodeId: node.id,
      sceneId: sceneId,
      linked: linked,
    );
    ref.read(appSceneContextStoreProvider).syncContext();
  }

  Future<void> _showAddLinkedScenesDialog(
    WorkspaceResourceLibraryFacade store,
    WorkspaceProjectSceneFacade projectScenes,
    WorldNodeRecord node,
  ) async {
    final linkedIds = node.linkedSceneIds.toSet();
    final candidates = [
      for (final scene in projectScenes.scenes)
        if (!linkedIds.contains(scene.id)) scene,
    ];
    final selectedIds = await showDialog<List<String>>(
      context: context,
      barrierLabel: '关闭',
      builder: (dialogContext) => _AddLinkedScenesDialog(scenes: candidates),
    );
    if (!mounted || selectedIds == null || selectedIds.isEmpty) return;
    setState(() {
      for (final sceneId in selectedIds) {
        store.setWorldNodeSceneLinked(
          nodeId: node.id,
          sceneId: sceneId,
          linked: true,
        );
      }
    });
    ref.read(appSceneContextStoreProvider).syncContext();
  }

  Future<void> _confirmDeleteNode(
    BuildContext context,
    WorkspaceResourceLibraryFacade store,
    WorkspaceProjectSceneFacade projectScenes,
    WorldNodeRecord node,
  ) async {
    final theme = Theme.of(context);
    final affectedScenes = _linkedScenes(projectScenes, node);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('将删除设定“${node.title}”。', style: theme.textTheme.bodyMedium),
        const SizedBox(height: AppDesignTokens.space12),
        if (affectedScenes.isEmpty)
          Text('这条设定当前没有关联场景。', style: theme.textTheme.bodySmall)
        else ...[
          Text(
            '受影响场景（${affectedScenes.length} 个）：',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: AppDesignTokens.space8),
          for (final scene in affectedScenes) ...[
            Text(
              '· ${scene.displayLocation}',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: AppDesignTokens.space4),
          ],
        ],
      ],
    );
    final shouldDelete = await showAppConfirmDialog(
      context: context,
      title: '删除设定',
      description: affectedScenes.isEmpty
          ? '删除后，这条设定会从设定资料中移除。'
          : '删除后，这条设定会从设定资料中移除，并与以下场景解除关联。',
      body: body,
      cancelText: '取消',
      confirmText: '删除',
      isDestructive: true,
    );
    if (!shouldDelete || !mounted) return;
    setState(() {
      store.deleteWorldNode(node.id);
      final visible = _visibleNodes(store.worldNodes);
      _selectedNodeId = visible.isEmpty ? null : visible.first.id;
    });
    ref.read(appSceneContextStoreProvider).syncContext();
  }

  Widget _buildRules(
    ThemeData theme,
    WorkspaceResourceLibraryFacade store,
    WorkspaceProjectSceneFacade projectScenes,
    WorldNodeRecord? current,
  ) {
    if (widget.uiState == WorldbuildingUiState.empty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('规则与引用', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          const WorldbuildingInfoBlock(
            title: '规则摘要',
            message: '创建设定后，这里会同步展示规则摘要与关联场景。',
          ),
        ],
      );
    }
    if (widget.uiState == WorldbuildingUiState.missingType) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('规则与引用', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          const WorldbuildingInfoBlock(
            title: '规则摘要',
            message: '类型缺失时，暂不把这条素材纳入规则摘要或引用索引。',
          ),
        ],
      );
    }

    final palette = desktopPalette(context);
    final linkedScenes = current == null
        ? const <SceneRecord>[]
        : _linkedScenes(projectScenes, current);
    return AppPremiumScrollbar(
      controller: _rulesScrollController,
      child: SingleChildScrollView(
        controller: _rulesScrollController,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('规则与引用', style: theme.textTheme.titleMedium),
                ),
                if (current != null)
                  OutlinedButton(
                    key: WorldbuildingPage.addRuleButtonKey,
                    onPressed: () => _appendRulePrompt(store, current),
                    child: const Text('新增规则'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '把地点、组织和规则绑定回具体场景，写作时就能直接看到限制条件。',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (current == null)
              const WorldbuildingInfoBlock(
                title: '规则摘要',
                message: '选择左侧的设定后，这里会显示规则摘要与关联场景。',
              )
            else ...[
              WorldbuildingEditableTextField(
                key: ValueKey<String>(
                  'worldbuilding-rule-editor-${current.id}',
                ),
                fieldKey: ValueKey<String>(
                  'worldbuilding-rule-field-${current.id}',
                ),
                label: '规则摘要',
                initialValue: current.ruleSummary,
                maxLines: 3,
                onChanged: (value) {
                  store.updateWorldNode(nodeId: current.id, ruleSummary: value);
                  ref.read(appSceneContextStoreProvider).syncContext();
                },
              ),
              const SizedBox(height: 8),
              WorldbuildingInfoBlock(
                title: '引用摘要',
                message: current.referenceSummary.isEmpty
                    ? current.summary
                    : current.referenceSummary,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '已关联场景（${linkedScenes.length}）',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  OutlinedButton(
                    key: WorldbuildingPage.addLinkedSceneButtonKey,
                    onPressed: () => _showAddLinkedScenesDialog(
                      store,
                      projectScenes,
                      current,
                    ),
                    child: const Text('添加关联场景'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (linkedScenes.isEmpty)
                Text(
                  '暂未关联场景，点击“添加关联场景”选择章节场景。',
                  style: theme.textTheme.bodySmall,
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final scene in linkedScenes)
                      InputChip(
                        key: WorldbuildingPage.linkedSceneChipKey(scene.id),
                        label: Text(scene.displayLocation),
                        onDeleted: () => _setSceneLinked(
                          store,
                          current,
                          scene.id,
                          linked: false,
                        ),
                        deleteIcon: Icon(
                          Icons.close,
                          key: WorldbuildingPage.unlinkSceneButtonKey(scene.id),
                          size: 16,
                          color: palette.secondaryText,
                        ),
                        deleteButtonTooltipMessage: '解除关联',
                        backgroundColor: palette.subtle,
                        side: BorderSide(color: palette.border),
                        labelStyle: theme.textTheme.bodySmall?.copyWith(
                          color: palette.foregroundPrimary,
                        ),
                      ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }

  bool _showFilterNoResults(List<WorldNodeRecord> visibleNodes) {
    if (widget.uiState == WorldbuildingUiState.filterNoResults) {
      return true;
    }
    return _searchController.text.trim().isNotEmpty && visibleNodes.isEmpty;
  }

  Widget _buildNodeFields(
    WorkspaceResourceLibraryFacade store,
    WorldNodeRecord current,
  ) {
    void onFieldChanged(
      String nodeId, {
      String? title,
      String? location,
      String? type,
      String? detail,
      String? summary,
      String? ruleSummary,
    }) {
      store.updateWorldNode(
        nodeId: nodeId,
        title: title,
        location: location,
        type: type,
        detail: detail,
        summary: summary,
        ruleSummary: ruleSummary,
      );
      ref.read(appSceneContextStoreProvider).syncContext();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WorldbuildingEditableTextField(
          key: ValueKey<String>('worldbuilding-title-editor-${current.id}'),
          fieldKey: ValueKey<String>(
            '${WorldbuildingPage.titleFieldKey.value}-${current.id}',
          ),
          label: '设定名称',
          initialValue: current.title,
          onChanged: (value) => onFieldChanged(current.id, title: value),
        ),
        const SizedBox(height: 8),
        WorldbuildingEditableTextField(
          key: ValueKey<String>('worldbuilding-location-editor-${current.id}'),
          fieldKey: ValueKey<String>(
            '${WorldbuildingPage.locationFieldKey.value}-${current.id}',
          ),
          label: '所在区域',
          initialValue: current.location,
          onChanged: (value) => onFieldChanged(current.id, location: value),
        ),
        const SizedBox(height: 8),
        WorldbuildingEditableTextField(
          key: ValueKey<String>('worldbuilding-type-editor-${current.id}'),
          fieldKey: ValueKey<String>(
            '${WorldbuildingPage.typeFieldKey.value}-${current.id}',
          ),
          label: '类型',
          initialValue: current.type,
          onChanged: (value) => onFieldChanged(current.id, type: value),
        ),
        const SizedBox(height: 8),
        WorldbuildingEditableTextField(
          key: ValueKey<String>('worldbuilding-detail-editor-${current.id}'),
          fieldKey: ValueKey<String>(
            '${WorldbuildingPage.detailFieldKey.value}-${current.id}',
          ),
          label: '附属信息',
          initialValue: current.detail,
          maxLines: 3,
          onChanged: (value) => onFieldChanged(current.id, detail: value),
        ),
        const SizedBox(height: 8),
        WorldbuildingEditableTextField(
          key: ValueKey<String>('worldbuilding-summary-editor-${current.id}'),
          fieldKey: ValueKey<String>(
            '${WorldbuildingPage.summaryFieldKey.value}-${current.id}',
          ),
          label: '设定摘要',
          initialValue: current.summary,
          maxLines: 3,
          onChanged: (value) => onFieldChanged(current.id, summary: value),
        ),
      ],
    );
  }
}

class _AddLinkedScenesDialog extends StatefulWidget {
  const _AddLinkedScenesDialog({required this.scenes});

  final List<SceneRecord> scenes;

  @override
  State<_AddLinkedScenesDialog> createState() => _AddLinkedScenesDialogState();
}

class _AddLinkedScenesDialogState extends State<_AddLinkedScenesDialog> {
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _selectedSceneIds = <String>{};
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = _query.trim().toLowerCase();
    final filtered = query.isEmpty
        ? widget.scenes
        : [
            for (final scene in widget.scenes)
              if (scene.displayLocation.toLowerCase().contains(query)) scene,
          ];
    return DesktopModalDialog(
      title: '添加关联场景',
      description: '按章节或场景名搜索，勾选后添加到当前设定。',
      width: 560,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: WorldbuildingPage.sceneSearchFieldKey,
            controller: _searchController,
            onChanged: (value) => setState(() => _query = value),
            decoration: const InputDecoration(
              labelText: '搜索场景',
              hintText: '输入章节或场景名',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: AppDesignTokens.space12),
          SizedBox(
            height: 300,
            child: filtered.isEmpty
                ? Center(
                    child: Text(
                      widget.scenes.isEmpty ? '没有可添加的未关联场景。' : '没有匹配的场景。',
                      style: theme.textTheme.bodySmall,
                    ),
                  )
                : ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final scene = filtered[index];
                      final selected = _selectedSceneIds.contains(scene.id);
                      return CheckboxListTile(
                        key: WorldbuildingPage.sceneOptionKey(scene.id),
                        value: selected,
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(scene.displayLocation),
                        onChanged: (checked) {
                          setState(() {
                            if (checked == true) {
                              _selectedSceneIds.add(scene.id);
                            } else {
                              _selectedSceneIds.remove(scene.id);
                            }
                          });
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: WorldbuildingPage.confirmAddScenesButtonKey,
          onPressed: _selectedSceneIds.isEmpty
              ? null
              : () => Navigator.of(
                  context,
                ).pop(List<String>.from(_selectedSceneIds)),
          child: const Text('添加'),
        ),
      ],
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/navigation/app_navigator.dart';
import '../../../app/state/app_workspace_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/app_dialog.dart';
import '../../../app/widgets/app_empty_state.dart';
import '../../../app/widgets/app_scrollbar.dart';
import '../../../app/widgets/app_list_filter.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../../domain/character_search.dart';
import 'character_library_components.dart';

export '../../../domain/character_search.dart' show characterSearchMatchRank;

enum CharacterLibraryUiState {
  ready,
  empty,
  searchNoResults,
  missingRequiredFields,
}

class CharacterLibraryPage extends ConsumerStatefulWidget {
  const CharacterLibraryPage({
    super.key,
    this.uiState = CharacterLibraryUiState.ready,
    this.initialCharacterId,
  });

  static const newCharacterButtonKey = ValueKey<String>(
    'character-library-new',
  );
  static const searchFieldKey = ValueKey<String>('character-library-search');
  static const yueRenKey = ValueKey<String>('character-library-yueren');
  static const nameFieldKey = ValueKey<String>('character-library-name-field');
  static const roleFieldKey = ValueKey<String>('character-library-role-field');
  static const noteFieldKey = ValueKey<String>('character-library-note-field');
  static const needFieldKey = ValueKey<String>('character-library-need-field');
  static const summaryFieldKey = ValueKey<String>(
    'character-library-summary-field',
  );
  static const deleteButtonKey = ValueKey<String>(
    'character-library-delete-button',
  );
  static const sidebarPanelKey = ValueKey<String>(
    'character-library-sidebar-panel',
  );
  static const detailPanelKey = ValueKey<String>(
    'character-library-detail-panel',
  );
  static const createCharacterNameFieldKey = ValueKey<String>(
    'character-library-create-name-field',
  );
  static const addLinkedSceneButtonKey = ValueKey<String>(
    'character-library-add-linked-scene',
  );

  final CharacterLibraryUiState uiState;
  final String? initialCharacterId;

  @override
  ConsumerState<CharacterLibraryPage> createState() =>
      _CharacterLibraryPageState();
}

class _CharacterLibraryPageState extends ConsumerState<CharacterLibraryPage> {
  String? _selectedCharacterId;
  int _sortIndex = 0;
  Timer? _syncContextTimer;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _sidebarScrollController = ScrollController();
  final ScrollController _detailScrollController = ScrollController();

  static const _sortOptions = <AppListSortOption<CharacterRecord>>[
    AppListSortOption(label: '按名称', compare: _compareByName),
    AppListSortOption(label: '按身份', compare: _compareByRole),
  ];

  static int _compareByName(CharacterRecord a, CharacterRecord b) =>
      a.name.compareTo(b.name);

  static int _compareByRole(CharacterRecord a, CharacterRecord b) =>
      a.role.compareTo(b.role);

  @override
  void initState() {
    super.initState();
    _selectedCharacterId = widget.initialCharacterId;
  }

  @override
  void dispose() {
    _syncContextTimer?.cancel();
    _searchController.dispose();
    _sidebarScrollController.dispose();
    _detailScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final workspace = ref.watch(appWorkspaceStoreProvider);
    final resources = workspace.resourceLibraryFacade;
    final projectScenes = workspace.projectSceneFacade;
    final characters = resources.characters;
    final visibleCharacters = _visibleCharacters(characters);
    final current = _resolveSelectedCharacter(characters, visibleCharacters);
    return DesktopShellFrame(
      header: DesktopHeaderBar(
        showBackButton: true,
        tabs: const ['书架', '作品资料', '编辑'],
        activeTabIndex: 1,
        onTabChanged: (i) async {
          final canNavigate = await AppNavTabs.confirmIfBlocked(context);
          if (!context.mounted || !canNavigate) return;
          Navigator.of(context).popUntil((route) => route.isFirst);
          if (i == 1) {
            AppNavigator.push(context, AppRoutes.workSettingsHub);
          } else if (i == 2) {
            AppNavigator.push(context, AppRoutes.workbench);
          }
        },
        actions: [
          DesignActionButton(
            key: CharacterLibraryPage.newCharacterButtonKey,
            icon: Icons.person_add,
            label: '新建角色',
            onPressed: () => _createCharacter(resources),
          ),
        ],
      ),
      body: Padding(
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
                key: CharacterLibraryPage.sidebarPanelKey,
                decoration: appPanelDecoration(context),
                padding: const EdgeInsets.all(18),
                child: _buildList(theme, visibleCharacters, current),
              ),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Container(
                key: CharacterLibraryPage.detailPanelKey,
                decoration: appPanelDecoration(context),
                padding: const EdgeInsets.all(20),
                child: _buildDetail(
                  theme,
                  resources,
                  projectScenes,
                  current,
                  visibleCharacters,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList(
    ThemeData theme,
    List<CharacterRecord> visibleCharacters,
    CharacterRecord? current,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('角色列表', style: theme.textTheme.titleMedium),
        const SizedBox(height: AppDesignTokens.space8),
        DesktopSearchField(
          fieldKey: CharacterLibraryPage.searchFieldKey,
          controller: _searchController,
          hintText: '搜索角色',
          onChanged: (_) => setState(() {}),
          width: double.infinity,
        ),
        const SizedBox(height: AppDesignTokens.space8),
        AppListSortDropdown<CharacterRecord>(
          options: _sortOptions,
          selectedIndex: _sortIndex,
          onChanged: (i) => setState(() => _sortIndex = i),
        ),
        const SizedBox(height: AppDesignTokens.space12),
        Expanded(child: _buildListContent(visibleCharacters, current)),
      ],
    );
  }

  Widget _buildListContent(
    List<CharacterRecord> visibleCharacters,
    CharacterRecord? current,
  ) {
    if (widget.uiState == CharacterLibraryUiState.empty) {
      return const AppEmptyState(
        title: '当前项目无角色',
        message: '点击右上角“新建角色”创建第一个角色。',
      );
    }
    if (_showSearchNoResults(visibleCharacters)) {
      return AppEmptyState(
        title: '没有找到匹配角色',
        message: '当前 0 个匹配。试试更短的名字、别名或身份关键词。',
        actions: [
          OutlinedButton(
            onPressed: () => setState(() {
              _searchController.clear();
            }),
            child: const Text('清空搜索'),
          ),
        ],
      );
    }
    if (visibleCharacters.isEmpty) {
      return const AppEmptyState(
        title: '还没有角色',
        message: '点击右上角“新建角色”创建第一个角色。',
      );
    }
    return AppPremiumScrollbar(
      controller: _sidebarScrollController,
      child: SingleChildScrollView(
        controller: _sidebarScrollController,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final character in visibleCharacters) ...[
              CharacterListButton(
                buttonKey: character.name == '岳人'
                    ? CharacterLibraryPage.yueRenKey
                    : null,
                label: character.name,
                selected: current?.id == character.id,
                onPressed: () => setState(() {
                  _selectedCharacterId = character.id;
                }),
              ),
              const SizedBox(height: AppDesignTokens.space8),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDetail(
    ThemeData theme,
    WorkspaceResourceLibraryFacade store,
    WorkspaceProjectSceneFacade projectScenes,
    CharacterRecord? current,
    List<CharacterRecord> visibleCharacters,
  ) {
    if (widget.uiState == CharacterLibraryUiState.empty) {
      return _buildEmptyCharacterCallToAction(store);
    }
    if (_showSearchNoResults(visibleCharacters)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('角色详情', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppDesignTokens.space12),
          Text('没有匹配角色，请调整左侧搜索。', style: theme.textTheme.bodySmall),
        ],
      );
    }
    if (widget.uiState == CharacterLibraryUiState.missingRequiredFields) {
      return AppPremiumScrollbar(
        controller: _detailScrollController,
        child: SingleChildScrollView(
          controller: _detailScrollController,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('角色详情', style: theme.textTheme.titleMedium),
              const SizedBox(height: AppDesignTokens.space12),
              const CharacterStateCard(
                title: '缺少必填字段',
                message: '当前人物还没有名字，因此这次暂不写入人物资料，也不会刷新写作工作台的人物摘要。',
              ),
              if (current != null) ...[
                const SizedBox(height: AppDesignTokens.space12),
                _buildCharacterFields(store, current),
              ],
            ],
          ),
        ),
      );
    }

    if (current == null) {
      if (store.characters.isEmpty) {
        return _buildEmptyCharacterCallToAction(store);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('角色详情', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppDesignTokens.space12),
          const Expanded(
            child: AppEmptyState(title: '没有可展示的角色', message: '请先搜索或新建一个角色。'),
          ),
        ],
      );
    }

    final linkedScenes = _linkedScenes(projectScenes, current);
    return AppPremiumScrollbar(
      controller: _detailScrollController,
      child: SingleChildScrollView(
        controller: _detailScrollController,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('角色详情', style: theme.textTheme.titleMedium),
                const Spacer(),
                Semantics(
                  button: true,
                  label: '删除角色 ${current.name}',
                  child: ExcludeSemantics(
                    child: TextButton.icon(
                      key: CharacterLibraryPage.deleteButtonKey,
                      onPressed: () => _confirmDeleteCharacter(
                        context,
                        store,
                        projectScenes,
                        current,
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: appDangerColor,
                      ),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('删除角色'),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppDesignTokens.space12),
            _buildCharacterFields(store, current),
            const SizedBox(height: AppDesignTokens.space16),
            if (current.referenceSummary.isNotEmpty ||
                current.summary.isNotEmpty)
              CharacterInfoBlock(
                title: '引用摘要',
                message: current.referenceSummary.isEmpty
                    ? current.summary
                    : current.referenceSummary,
              ),
            if (current.referenceSummary.isNotEmpty ||
                current.summary.isNotEmpty)
              const SizedBox(height: AppDesignTokens.space12),
            Row(
              children: [
                Text('已关联场景', style: theme.textTheme.bodySmall),
                const SizedBox(width: AppDesignTokens.space8),
                TextButton.icon(
                  key: CharacterLibraryPage.addLinkedSceneButtonKey,
                  onPressed: () =>
                      _addLinkedScenes(store, projectScenes, current),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('添加关联场景'),
                ),
              ],
            ),
            const SizedBox(height: AppDesignTokens.space4),
            if (linkedScenes.isEmpty)
              Text('尚未关联场景', style: theme.textTheme.bodySmall)
            else
              Wrap(
                spacing: AppDesignTokens.space8,
                runSpacing: AppDesignTokens.space8,
                children: [
                  for (final scene in linkedScenes)
                    InputChip(
                      label: Text(scene.displayLocation),
                      onDeleted: () => store.setCharacterSceneLinked(
                        characterId: current.id,
                        sceneId: scene.id,
                        linked: false,
                      ),
                      deleteButtonTooltipMessage: '移除关联',
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyCharacterCallToAction(
    WorkspaceResourceLibraryFacade store,
  ) {
    return AppEmptyState(
      style: AppEmptyStateStyle.prominent,
      title: '创建第一个角色',
      message: '先建立主要人物，再为其填写角色定位、Fear、Need 和引用场景。',
      actions: [
        FilledButton(
          onPressed: () => _createCharacter(store),
          child: const Text('新建角色'),
        ),
      ],
    );
  }

  List<SceneRecord> _linkedScenes(
    WorkspaceProjectSceneFacade projectScenes,
    CharacterRecord character,
  ) {
    final linkedIds = character.linkedSceneIds.toSet();
    if (linkedIds.isEmpty) {
      return const [];
    }
    return [
      for (final scene in projectScenes.scenes)
        if (linkedIds.contains(scene.id)) scene,
    ];
  }

  List<String> _linkedSceneLocations(
    WorkspaceProjectSceneFacade projectScenes,
    CharacterRecord character,
  ) {
    final scenesById = {
      for (final scene in projectScenes.scenes) scene.id: scene,
    };
    return [
      for (final sceneId in character.linkedSceneIds)
        scenesById[sceneId]?.displayLocation ?? '未找到场景（$sceneId）',
    ];
  }

  List<CharacterRecord> _visibleCharacters(List<CharacterRecord> characters) {
    final query = _searchController.text.trim();
    final activeSort = _sortOptions[_sortIndex];
    if (query.isEmpty) {
      return applyListFilter(items: characters, activeSort: activeSort);
    }
    final matches = <({int index, CharacterRecord character, int rank})>[];
    for (var i = 0; i < characters.length; i++) {
      final character = characters[i];
      final rank = characterSearchMatchRank(character, query);
      if (rank >= 4) continue;
      matches.add((index: i, character: character, rank: rank));
    }
    matches.sort((a, b) {
      final rankCompare = a.rank.compareTo(b.rank);
      if (rankCompare != 0) return rankCompare;
      final sortCompare = activeSort.compare(a.character, b.character);
      if (sortCompare != 0) return sortCompare;
      return a.index.compareTo(b.index);
    });
    return [for (final match in matches) match.character];
  }

  CharacterRecord? _resolveSelectedCharacter(
    List<CharacterRecord> characters,
    List<CharacterRecord> visibleCharacters,
  ) {
    if (visibleCharacters.isEmpty) {
      return null;
    }
    if (_selectedCharacterId != null) {
      final match = visibleCharacters.cast<CharacterRecord?>().firstWhere(
        (c) => c?.id == _selectedCharacterId,
        orElse: () => null,
      );
      if (match != null) {
        return match;
      }
    }
    return characters.isEmpty ? null : visibleCharacters.first;
  }

  Future<void> _createCharacter(WorkspaceResourceLibraryFacade store) async {
    final name = await showDialog<String>(
      context: context,
      barrierLabel: '关闭',
      builder: (dialogContext) => const _CreateCharacterDialog(),
    );
    if (name == null || name.isEmpty || !mounted) {
      return;
    }
    setState(() {
      final newCharacter = store.createCharacter();
      store.updateCharacter(characterId: newCharacter.id, name: name);
      _selectedCharacterId = newCharacter.id;
      _searchController.clear();
    });
  }

  Future<void> _addLinkedScenes(
    WorkspaceResourceLibraryFacade store,
    WorkspaceProjectSceneFacade projectScenes,
    CharacterRecord current,
  ) async {
    final linkedIds = current.linkedSceneIds.toSet();
    final candidates = [
      for (final scene in projectScenes.scenes)
        if (!linkedIds.contains(scene.id)) scene,
    ];
    final selectedSceneIds = await showDialog<List<String>>(
      context: context,
      barrierLabel: '关闭',
      builder: (dialogContext) =>
          CharacterSceneLinkPickerDialog(candidateScenes: candidates),
    );
    if (selectedSceneIds == null || selectedSceneIds.isEmpty || !mounted) {
      return;
    }
    for (final sceneId in selectedSceneIds) {
      store.setCharacterSceneLinked(
        characterId: current.id,
        sceneId: sceneId,
        linked: true,
      );
    }
  }

  Future<void> _confirmDeleteCharacter(
    BuildContext context,
    WorkspaceResourceLibraryFacade store,
    WorkspaceProjectSceneFacade projectScenes,
    CharacterRecord character,
  ) async {
    final linkedLocations = _linkedSceneLocations(projectScenes, character);
    final theme = Theme.of(context);
    final hasLinkedScenes = linkedLocations.isNotEmpty;
    final shouldDelete = await showAppConfirmDialog(
      context: context,
      title: hasLinkedScenes ? '删除被引用角色？' : '删除角色',
      description: hasLinkedScenes
          ? '角色“${character.name}”仍被以下 ${linkedLocations.length} 个场景引用。继续删除会导致相关场景失去角色绑定。'
          : '删除后，角色资料和场景引用关系都会被移除。',
      body: hasLinkedScenes
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '角色“${character.name}”',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: AppDesignTokens.space12),
                Text(
                  '受影响场景（${linkedLocations.length}）',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: AppDesignTokens.space4),
                for (final location in linkedLocations)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppDesignTokens.space4,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('· '),
                        Expanded(child: Text(location)),
                      ],
                    ),
                  ),
              ],
            )
          : Text(character.name, style: theme.textTheme.bodyMedium),
      cancelText: '取消',
      confirmText: hasLinkedScenes ? '确认删除' : '删除',
      isDestructive: true,
    );
    if (!shouldDelete || !mounted) {
      return;
    }
    setState(() {
      store.deleteCharacter(character.id);
      final visible = _visibleCharacters(store.characters);
      _selectedCharacterId = visible.isEmpty ? null : visible.first.id;
    });
    ref.read(appSceneContextStoreProvider).syncContext();
  }

  bool _showSearchNoResults(List<CharacterRecord> visibleCharacters) {
    if (widget.uiState == CharacterLibraryUiState.searchNoResults) {
      return true;
    }
    return _searchController.text.trim().isNotEmpty &&
        visibleCharacters.isEmpty;
  }

  Widget _buildCharacterFields(
    WorkspaceResourceLibraryFacade store,
    CharacterRecord current,
  ) {
    void onFieldChanged(
      String characterId, {
      String? name,
      String? role,
      String? note,
      String? need,
      String? summary,
    }) {
      store.updateCharacter(
        characterId: characterId,
        name: name,
        role: role,
        note: note,
        need: need,
        summary: summary,
      );
      _syncContextTimer?.cancel();
      _syncContextTimer = Timer(const Duration(milliseconds: 400), () {
        if (mounted) {
          ref.read(appSceneContextStoreProvider).syncContext();
        }
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CharacterEditableTextField(
          fieldKey: ValueKey<String>(
            '${CharacterLibraryPage.nameFieldKey.value}-${current.id}',
          ),
          label: '姓名',
          initialValue: current.name,
          onChanged: (value) => onFieldChanged(current.id, name: value),
        ),
        const SizedBox(height: AppDesignTokens.space8),
        CharacterEditableTextField(
          fieldKey: ValueKey<String>(
            '${CharacterLibraryPage.roleFieldKey.value}-${current.id}',
          ),
          label: '身份',
          initialValue: current.role,
          onChanged: (value) => onFieldChanged(current.id, role: value),
        ),
        const SizedBox(height: AppDesignTokens.space8),
        CharacterEditableTextField(
          fieldKey: ValueKey<String>(
            '${CharacterLibraryPage.noteFieldKey.value}-${current.id}',
          ),
          label: '笔记',
          initialValue: current.note,
          maxLines: 3,
          onChanged: (value) => onFieldChanged(current.id, note: value),
        ),
        const SizedBox(height: AppDesignTokens.space8),
        CharacterEditableTextField(
          fieldKey: ValueKey<String>(
            '${CharacterLibraryPage.needFieldKey.value}-${current.id}',
          ),
          label: '核心需求',
          initialValue: current.need,
          maxLines: 3,
          onChanged: (value) => onFieldChanged(current.id, need: value),
        ),
        const SizedBox(height: AppDesignTokens.space8),
        CharacterEditableTextField(
          fieldKey: ValueKey<String>(
            '${CharacterLibraryPage.summaryFieldKey.value}-${current.id}',
          ),
          label: '人物摘要',
          initialValue: current.summary,
          maxLines: 3,
          onChanged: (value) => onFieldChanged(current.id, summary: value),
        ),
      ],
    );
  }
}

class _CreateCharacterDialog extends StatefulWidget {
  const _CreateCharacterDialog();

  @override
  State<_CreateCharacterDialog> createState() => _CreateCharacterDialogState();
}

class _CreateCharacterDialogState extends State<_CreateCharacterDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(_controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return DesktopModalDialog(
      title: '新建角色',
      description: '为角色起个名字，创建后可以继续补充身份、需求和场景引用。',
      width: 520,
      body: TextField(
        key: CharacterLibraryPage.createCharacterNameFieldKey,
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: '角色名', hintText: '输入角色名'),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('创建')),
      ],
    );
  }
}

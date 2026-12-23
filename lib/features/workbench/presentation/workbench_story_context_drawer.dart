import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../domain/story_context_models.dart';
import 'workbench_entity_hover_card.dart';

enum _ContextTab {
  continuity('前情记忆', '本场暂无前情记忆'),
  foreshadowing('伏笔追踪', '本场暂无伏笔'),
  entities('人物与设定', '本场暂无人物与设定');

  const _ContextTab(this.label, this.emptyMessage);

  final String label;
  final String emptyMessage;
}

class WorkbenchStoryContextDrawer extends StatefulWidget {
  const WorkbenchStoryContextDrawer({
    super.key,
    required this.contextData,
    this.sceneGoal = '',
    this.beatSummaries = const [],
    this.previousSceneTail = '',
    this.previousSceneTailLoading = false,
    this.previousSceneTailError,
    this.isLoading = false,
    this.loadError,
    this.onRetry,
    this.onUpdateSceneGoal,
    this.initialFocusedEntityId,
    this.focusRequest = 0,
    required this.onClose,
    this.onOpenCharacters,
  });

  final PointInTimeStoryContext? contextData;
  final String sceneGoal;
  final List<String> beatSummaries;
  final String previousSceneTail;
  final bool previousSceneTailLoading;
  final String? previousSceneTailError;
  final bool isLoading;
  final String? loadError;
  final VoidCallback? onRetry;
  final ValueChanged<String>? onUpdateSceneGoal;
  final String? initialFocusedEntityId;
  final int focusRequest;
  final VoidCallback onClose;
  final VoidCallback? onOpenCharacters;

  @override
  State<WorkbenchStoryContextDrawer> createState() =>
      _WorkbenchStoryContextDrawerState();
}

class _WorkbenchStoryContextDrawerState
    extends State<WorkbenchStoryContextDrawer> {
  final _focusedEntry = GlobalKey();
  _ContextTab _tab = _ContextTab.continuity;
  bool _showPreviousTail = false;
  bool _showProjectLibrary = false;
  bool _editingGoal = false;
  final Set<String> _expandedCharacterIds = <String>{};
  String? _goalSaveError;
  late final TextEditingController _goalController = TextEditingController(
    text: widget.sceneGoal,
  );

  @override
  void dispose() {
    _goalController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _focusEntity();
  }

  @override
  void didUpdateWidget(WorkbenchStoryContextDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sceneGoal != widget.sceneGoal && !_editingGoal) {
      _goalController.text = widget.sceneGoal;
    }
    if (oldWidget.initialFocusedEntityId != widget.initialFocusedEntityId ||
        oldWidget.focusRequest != widget.focusRequest ||
        (oldWidget.contextData == null && widget.contextData != null)) {
      _focusEntity();
    }
  }

  void _focusEntity() {
    final data = widget.contextData;
    final id = widget.initialFocusedEntityId;
    if (data == null || id == null) return;

    final focusedCharacter = [
      ...data.entities,
      ...data.projectLibraryEntities,
    ].any((card) => card.id == id && card.kind == ContextEntityKind.character);
    if (focusedCharacter) {
      _expandedCharacterIds.add(id);
    }

    bool hasEntity(List<ContextEntityCard> cards) =>
        cards.any((card) => card.id == id);

    if (hasEntity(data.continuitySummaries)) {
      _tab = _ContextTab.continuity;
    } else if (hasEntity(data.overdueForeshadowing) ||
        hasEntity(data.unresolvedForeshadowing) ||
        hasEntity(data.resolvedForeshadowing)) {
      _tab = _ContextTab.foreshadowing;
    } else if (hasEntity(data.entities)) {
      _tab = _ContextTab.entities;
      if (hasEntity(data.projectLibraryEntities)) {
        _showProjectLibrary = true;
      }
    } else {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_focusedEntry.currentContext case final entryContext?) {
        Scrollable.ensureVisible(entryContext);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final data = widget.contextData;

    return SizedBox(
      width: DesktopLayoutTokens.workbenchToolWindowWidth,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.sidebar,
          border: Border(left: BorderSide(color: palette.border)),
        ),
        child: Material(
          color: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.all(AppDesignTokens.space16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('设定与目标', style: theme.textTheme.titleSmall),
                    ),
                    IconButton(
                      tooltip: '关闭故事上下文',
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: AppDesignTokens.space8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppDesignTokens.space12),
                  decoration: BoxDecoration(
                    color: palette.canvas,
                    border: Border.all(color: palette.border),
                    borderRadius: AppDesignTokens.borderRadiusMedium,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '本场目标',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: palette.primary,
                              fontWeight: AppDesignTokens.weightSemibold,
                            ),
                          ),
                          const Spacer(),
                          if (widget.onUpdateSceneGoal != null && !_editingGoal)
                            InkWell(
                              borderRadius: AppDesignTokens.borderRadiusSmall,
                              onTap: () {
                                _goalController.text = widget.sceneGoal;
                                setState(() => _editingGoal = true);
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 2,
                                ),
                                child: Text(
                                  widget.sceneGoal.trim().isEmpty ? '添加' : '编辑',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: palette.secondaryText,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (_editingGoal) ...[
                        TextField(
                          controller: _goalController,
                          autofocus: true,
                          minLines: 2,
                          maxLines: 4,
                          style: theme.textTheme.bodySmall,
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: '写下本场要推进的剧情或情绪转折…',
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () {
                                _goalController.text = widget.sceneGoal;
                                setState(() => _editingGoal = false);
                              },
                              child: const Text('取消'),
                            ),
                            const SizedBox(width: 4),
                            FilledButton(
                              onPressed: () {
                                try {
                                  widget.onUpdateSceneGoal?.call(
                                    _goalController.text,
                                  );
                                  setState(() {
                                    _goalSaveError = null;
                                    _editingGoal = false;
                                  });
                                } catch (error) {
                                  setState(
                                    () => _goalSaveError = '保存失败：$error',
                                  );
                                }
                              },
                              child: const Text('保存'),
                            ),
                          ],
                        ),
                        if (_goalSaveError != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              _goalSaveError!,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: palette.danger,
                              ),
                            ),
                          ),
                      ] else if (widget.sceneGoal.trim().isNotEmpty)
                        SelectableText(
                          widget.sceneGoal.trim(),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: palette.foregroundPrimary,
                            height: 1.5,
                          ),
                        )
                      else
                        Text(
                          '未设定',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: palette.tertiaryText,
                          ),
                        ),
                      for (final beat in widget.beatSummaries.where(
                        (b) => b.trim().isNotEmpty,
                      ))
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            '· ${beat.trim()}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: palette.secondaryText,
                              height: 1.45,
                            ),
                          ),
                        ),
                      if (widget.previousSceneTailError != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  '上一场结尾读取失败：${widget.previousSceneTailError}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: palette.danger,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ),
                            if (widget.onRetry != null)
                              TextButton(
                                key: const ValueKey(
                                  'story-context-previous-tail-retry',
                                ),
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(
                                    0,
                                    AppDesignTokens.space32,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppDesignTokens.space8,
                                  ),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: widget.onRetry,
                                child: const Text('重试'),
                              ),
                          ],
                        ),
                      ] else if (widget.previousSceneTailLoading) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '正在读取上一场结尾…',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: palette.secondaryText,
                              ),
                            ),
                          ],
                        ),
                      ] else if (widget.previousSceneTail
                          .trim()
                          .isNotEmpty) ...[
                        const SizedBox(height: 8),
                        InkWell(
                          borderRadius: AppDesignTokens.borderRadiusSmall,
                          onTap: () => setState(
                            () => _showPreviousTail = !_showPreviousTail,
                          ),
                          child: Row(
                            children: [
                              Text(
                                '接续上文',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: palette.secondaryText,
                                ),
                              ),
                              Icon(
                                _showPreviousTail
                                    ? Icons.keyboard_arrow_up
                                    : Icons.keyboard_arrow_down,
                                size: 14,
                                color: palette.tertiaryText,
                              ),
                            ],
                          ),
                        ),
                        if (_showPreviousTail) ...[
                          const SizedBox(height: 4),
                          SelectableText(
                            widget.previousSceneTail.trim(),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: palette.secondaryText,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppDesignTokens.space8),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<_ContextTab>(
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(
                      foregroundColor: palette.foregroundPrimary,
                      selectedForegroundColor: palette.foregroundPrimary,
                      backgroundColor: palette.surface,
                      selectedBackgroundColor: palette.subtle,
                      side: BorderSide(color: palette.border),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppDesignTokens.space4,
                      ),
                    ),
                    segments: [
                      for (final tab in _ContextTab.values)
                        ButtonSegment(
                          value: tab,
                          label: Text(
                            tab.label,
                            textAlign: TextAlign.center,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    selected: {_tab},
                    onSelectionChanged: (selection) =>
                        setState(() => _tab = selection.single),
                  ),
                ),
                const SizedBox(height: AppDesignTokens.space8),
                Expanded(
                  child: widget.loadError != null
                      ? _buildErrorState(theme, palette)
                      : data == null
                      ? widget.isLoading
                            ? _buildLoadingState(theme, palette)
                            : const Center(child: Text('本场暂无故事上下文'))
                      : _buildTab(data),
                ),
                if (_tab == _ContextTab.entities &&
                    widget.onOpenCharacters != null) ...[
                  Divider(color: palette.border),
                  TextButton(
                    onPressed: widget.onOpenCharacters,
                    child: const Text('打开人物库'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingState(ThemeData theme, DesktopPalette palette) {
    return Center(
      key: const ValueKey('story-context-loading'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(height: AppDesignTokens.space8),
          Text(
            '正在读取故事上下文…',
            style: theme.textTheme.bodySmall?.copyWith(
              color: palette.secondaryText,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(ThemeData theme, DesktopPalette palette) {
    return Center(
      key: const ValueKey('story-context-error'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppDesignTokens.space8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: palette.danger, size: 20),
            const SizedBox(height: AppDesignTokens.space8),
            Text(
              '故事上下文读取失败',
              style: theme.textTheme.titleSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppDesignTokens.space4),
            Text(
              widget.loadError!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.secondaryText,
                height: 1.4,
              ),
              textAlign: TextAlign.center,
            ),
            if (widget.onRetry != null) ...[
              const SizedBox(height: AppDesignTokens.space12),
              OutlinedButton(
                key: const ValueKey('story-context-retry'),
                onPressed: widget.onRetry,
                child: const Text('重试'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTab(PointInTimeStoryContext data) {
    if (_tab == _ContextTab.entities) {
      return _buildEntitiesTab(data);
    }
    final groups = switch (_tab) {
      _ContextTab.continuity => [(null, data.continuitySummaries)],
      _ContextTab.foreshadowing => _foreshadowingGroups(data),
      _ContextTab.entities => const <(String?, List<ContextEntityCard>)>[],
    };
    final nonEmptyGroups = groups.where((group) => group.$2.isNotEmpty);
    if (nonEmptyGroups.isEmpty) {
      return Center(child: Text(_tab.emptyMessage));
    }

    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    return SingleChildScrollView(
      key: ValueKey(_tab),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (label, entries) in nonEmptyGroups) ...[
            if (label != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppDesignTokens.space8,
                ),
                child: Text(label, style: theme.textTheme.labelLarge),
              ),
            for (var index = 0; index < entries.length; index++) ...[
              if (index > 0) Divider(color: palette.border),
              _buildEntry(entries[index]),
            ],
          ],
        ],
      ),
    );
  }

  static const _entityKinds = [
    ContextEntityKind.character,
    ContextEntityKind.prop,
    ContextEntityKind.location,
    ContextEntityKind.worldRule,
  ];

  List<(String, List<ContextEntityCard>)> _groupEntitiesByKind(
    List<ContextEntityCard> cards,
  ) => [
    for (final kind in _entityKinds)
      (
        workbenchContextEntityKindLabel(kind),
        cards.where((card) => card.kind == kind).toList(),
      ),
  ];

  Widget _buildEntitiesTab(PointInTimeStoryContext data) {
    final sceneCards = data.currentSceneEntities
        .where((card) => _entityKinds.contains(card.kind))
        .toList();
    final projectCards = data.projectLibraryEntities
        .where((card) => _entityKinds.contains(card.kind))
        .toList();
    if (sceneCards.isEmpty && projectCards.isEmpty) {
      return Center(child: Text(_tab.emptyMessage));
    }

    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final sceneGroups = _groupEntitiesByKind(
      sceneCards,
    ).where((group) => group.$2.isNotEmpty);
    final projectGroups = _groupEntitiesByKind(
      projectCards,
    ).where((group) => group.$2.isNotEmpty);

    return SingleChildScrollView(
      key: ValueKey(_tab),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sceneGroups.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppDesignTokens.space12,
              ),
              child: Text(
                '本章暂无直接绑定或正文提及的人物与设定',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.secondaryText,
                ),
              ),
            )
          else
            for (final (label, entries) in sceneGroups) ...[
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppDesignTokens.space8,
                ),
                child: Text(label, style: theme.textTheme.labelLarge),
              ),
              for (var index = 0; index < entries.length; index++) ...[
                if (index > 0) Divider(color: palette.border),
                _buildEntry(entries[index]),
              ],
            ],
          if (projectCards.isNotEmpty) ...[
            const SizedBox(height: AppDesignTokens.space8),
            Divider(color: palette.border),
            InkWell(
              key: const ValueKey<String>(
                'story-context-project-library-toggle',
              ),
              onTap: () =>
                  setState(() => _showProjectLibrary = !_showProjectLibrary),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppDesignTokens.space8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '项目资料（全书 · ${projectCards.length}）',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: palette.secondaryText,
                        ),
                      ),
                    ),
                    Icon(
                      _showProjectLibrary
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 18,
                      color: palette.tertiaryText,
                    ),
                  ],
                ),
              ),
            ),
            if (_showProjectLibrary)
              for (final (label, entries) in projectGroups) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppDesignTokens.space8,
                  ),
                  child: Text(
                    '$label · 全书',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: palette.secondaryText,
                    ),
                  ),
                ),
                for (var index = 0; index < entries.length; index++) ...[
                  if (index > 0) Divider(color: palette.border),
                  _buildEntry(entries[index]),
                ],
              ],
          ],
        ],
      ),
    );
  }

  List<(String, List<ContextEntityCard>)> _foreshadowingGroups(
    PointInTimeStoryContext data,
  ) {
    final overdueIds = {for (final card in data.overdueForeshadowing) card.id};
    return [
      ('疑似遗忘', data.overdueForeshadowing),
      (
        '未回收',
        data.unresolvedForeshadowing
            .where((card) => !overdueIds.contains(card.id))
            .toList(),
      ),
      ('已回收', data.resolvedForeshadowing),
    ];
  }

  void _toggleCharacter(String id) {
    setState(() {
      if (!_expandedCharacterIds.remove(id)) {
        _expandedCharacterIds.add(id);
      }
    });
  }

  Widget _buildEntry(ContextEntityCard card) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final focused = card.id == widget.initialFocusedEntityId;
    final collapsible = card.kind == ContextEntityKind.character;
    final expanded = !collapsible || _expandedCharacterIds.contains(card.id);
    final title = Text(card.title, style: theme.textTheme.titleSmall);
    final header = collapsible
        ? Semantics(
            button: true,
            hint: expanded ? '折叠人物档案' : '展开人物档案',
            child: InkWell(
              key: ValueKey('story-context-entity-row-${card.id}'),
              borderRadius: AppDesignTokens.borderRadiusSmall,
              onTap: () => _toggleCharacter(card.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(child: title),
                    IconButton(
                      key: ValueKey('story-context-entity-toggle-${card.id}'),
                      tooltip: expanded ? '折叠人物档案' : '展开人物档案',
                      onPressed: () => _toggleCharacter(card.id),
                      iconSize: 18,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 28,
                        height: 28,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        expanded ? Icons.expand_less : Icons.expand_more,
                        color: palette.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        : Row(children: [Expanded(child: title)]);
    return Container(
      key: focused ? _focusedEntry : null,
      decoration: focused
          ? BoxDecoration(
              color: palette.subtle,
              border: Border(left: BorderSide(color: palette.accentPrimary)),
            )
          : null,
      padding: const EdgeInsets.all(AppDesignTokens.space8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          if (card.subtitle.isNotEmpty)
            Text(card.subtitle, style: theme.textTheme.labelMedium),
          if (expanded) ...[
            WorkbenchContextEntityDetails(card: card),
            const SizedBox(height: AppDesignTokens.space8),
            WorkbenchContextSourceLabel(provenance: card.provenance),
          ],
        ],
      ),
    );
  }
}

class WorkbenchForeshadowingHintBanner extends StatelessWidget {
  const WorkbenchForeshadowingHintBanner({
    super.key,
    required this.hints,
    required this.onInspect,
    required this.onDismiss,
  });

  final List<ForeshadowingTriggerHint> hints;
  final VoidCallback onInspect;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    if (hints.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final first = hints.first;
    final count = hints.length;
    final hasOverdue = hints.any((hint) => hint.isOverdue);
    final summary = '命中伏笔：「${first.hint}」（埋于 ${first.plantedInSceneLabel}）';

    return Material(
      color: palette.elevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDesignTokens.radiusFull),
        side: BorderSide(color: palette.border),
      ),
      child: Padding(
        padding: const EdgeInsets.only(
          left: AppDesignTokens.space12,
          right: AppDesignTokens.space4,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.bookmark_outline,
              color: palette.primary,
              size: AppDesignTokens.iconSmall,
            ),
            const SizedBox(width: AppDesignTokens.space8),
            Flexible(
              child: Text(
                summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium,
              ),
            ),
            if (count > 1) ...[
              const SizedBox(width: AppDesignTokens.space4),
              Text('等 $count 条', style: theme.textTheme.labelMedium),
            ],
            if (hasOverdue) ...[
              const SizedBox(width: AppDesignTokens.space8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.subtle,
                  borderRadius: AppDesignTokens.borderRadiusSmall,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDesignTokens.space8,
                    vertical: AppDesignTokens.space4,
                  ),
                  child: Text('疑似遗忘', style: theme.textTheme.labelMedium),
                ),
              ),
            ],
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(0, AppDesignTokens.space32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onInspect,
              child: const Text('查看'),
            ),
            IconButton(
              constraints: const BoxConstraints.tightFor(
                width: AppDesignTokens.space32,
                height: AppDesignTokens.space32,
              ),
              padding: EdgeInsets.zero,
              tooltip: '关闭伏笔提示',
              onPressed: onDismiss,
              icon: const Icon(Icons.close, size: AppDesignTokens.iconSmall),
            ),
          ],
        ),
      ),
    );
  }
}

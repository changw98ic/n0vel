import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../../../domain/workspace_models.dart';

class WorkbenchReferenceChapterPane extends StatefulWidget {
  const WorkbenchReferenceChapterPane({
    super.key,
    required this.scenes,
    required this.currentEditingSceneId,
    required this.selectedSceneId,
    required this.readSceneText,
    required this.onSelectScene,
    required this.onSwitchToEdit,
    required this.onClose,
  });

  final List<SceneRecord> scenes;
  final String currentEditingSceneId;
  final String? selectedSceneId;
  final Future<String> Function(String sceneId) readSceneText;
  final ValueChanged<String> onSelectScene;
  final ValueChanged<SceneRecord> onSwitchToEdit;
  final VoidCallback onClose;

  @override
  State<WorkbenchReferenceChapterPane> createState() =>
      _WorkbenchReferenceChapterPaneState();
}

class _WorkbenchReferenceChapterPaneState
    extends State<WorkbenchReferenceChapterPane> {
  Future<String>? _textFuture;
  String? _loadedSceneId;

  SceneRecord? get _activeScene {
    if (widget.scenes.isEmpty) return null;
    if (widget.selectedSceneId != null) {
      for (final scene in widget.scenes) {
        if (scene.id == widget.selectedSceneId) return scene;
      }
    }
    for (final scene in widget.scenes) {
      if (scene.id != widget.currentEditingSceneId) return scene;
    }
    return widget.scenes.first;
  }

  @override
  void initState() {
    super.initState();
    _syncFuture();
  }

  @override
  void didUpdateWidget(WorkbenchReferenceChapterPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncFuture();
  }

  void _syncFuture() {
    final scene = _activeScene;
    if (scene == null) {
      _loadedSceneId = null;
      _textFuture = null;
      return;
    }
    if (scene.id != _loadedSceneId) {
      _loadedSceneId = scene.id;
      _textFuture = widget.readSceneText(scene.id);
    }
  }

  void _stepScene(int delta) {
    final scene = _activeScene;
    if (scene == null || widget.scenes.length <= 1) return;
    final index = widget.scenes.indexWhere((s) => s.id == scene.id);
    if (index == -1) return;
    final next = (index + delta + widget.scenes.length) % widget.scenes.length;
    widget.onSelectScene(widget.scenes[next].id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final scene = _activeScene;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.sidebar,
        border: Border(left: BorderSide(color: palette.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppDesignTokens.space16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('章节对照', style: theme.textTheme.titleSmall),
                ),
                IconButton(
                  tooltip: '上一章',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.scenes.length > 1
                      ? () => _stepScene(-1)
                      : null,
                  icon: const Icon(Icons.chevron_left, size: 18),
                ),
                IconButton(
                  tooltip: '下一章',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.scenes.length > 1
                      ? () => _stepScene(1)
                      : null,
                  icon: const Icon(Icons.chevron_right, size: 18),
                ),
                IconButton(
                  tooltip: '关闭章节对照',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
            const SizedBox(height: AppDesignTokens.space8),
            if (scene == null)
              const Expanded(child: Center(child: Text('当前作品暂无章节')))
            else ...[
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: scene.id,
                      isExpanded: true,
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: palette.elevated,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: AppDesignTokens.borderRadiusSmall,
                          borderSide: BorderSide(color: palette.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: AppDesignTokens.borderRadiusSmall,
                          borderSide: BorderSide(color: palette.border),
                        ),
                      ),
                      items: [
                        for (final item in widget.scenes)
                          DropdownMenuItem(
                            value: item.id,
                            child: Text(
                              item.id == widget.currentEditingSceneId
                                  ? '${item.title}（当前）'
                                  : item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                      ],
                      onChanged: (id) {
                        if (id != null) widget.onSelectScene(id);
                      },
                    ),
                  ),
                  if (scene.id != widget.currentEditingSceneId) ...[
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: () => widget.onSwitchToEdit(scene),
                      child: const Text('去编辑'),
                    ),
                  ],
                ],
              ),
              if (scene.summary.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: palette.canvas,
                    borderRadius: AppDesignTokens.borderRadiusSmall,
                    border: Border.all(color: palette.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '本场目标',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: palette.primary,
                          fontWeight: AppDesignTokens.weightSemibold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        scene.summary.trim(),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.secondaryText,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: palette.elevated,
                    borderRadius: AppDesignTokens.borderRadiusMedium,
                    border: Border.all(
                      color: palette.border.withValues(alpha: 0.7),
                    ),
                  ),
                  child: FutureBuilder<String>(
                    future: _textFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        );
                      }
                      if (snapshot.hasError) {
                        return Center(
                          child: Text(
                            '读取章节失败：${snapshot.error}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                        );
                      }
                      final content = (snapshot.data ?? '').trim();
                      if (content.isEmpty) {
                        return Center(
                          child: Text(
                            '本章暂无正文',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: palette.tertiaryText,
                            ),
                          ),
                        );
                      }
                      return SingleChildScrollView(
                        child: SelectableText(
                          content,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: palette.foregroundPrimary,
                            height: 1.85,
                            letterSpacing: 0.2,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

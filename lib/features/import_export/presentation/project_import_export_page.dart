import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/navigation/app_navigator.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/app_scrollbar.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../../domain/workspace_models.dart';
import '../data/external_document_importer.dart';
import '../data/import_export_progress.dart';
import '../data/local_file_picker.dart';
import '../data/markdown_zip_exporter.dart';
import '../data/standard_format_exporter.dart';
import 'annotation_placement_dialog.dart';
import 'external_import_preview_dialog.dart';
import 'import_export_components.dart';

enum _ZipExportChapterScope { all, selected }

enum _SingleFileExportChapterScope { all, current, selected }

({String message, bool isError}) formatExternalImportOutcome({
  required ExternalImportResult result,
  required int unreadableFileCount,
}) {
  final issueMessages = <String>[
    if (unreadableFileCount > 0) '有 $unreadableFileCount 个文件未能读取，未导入。',
    if (result.unmatchedAnnotationCount > 0)
      '有 ${result.unmatchedAnnotationCount} 条批注未能找到对应章节或原句，未导入。',
    if (result.invalidAnnotationCount > 0)
      '有 ${result.invalidAnnotationCount} 条批注记录格式错误，未导入。',
    if (result.invalidSubSceneCount > 0)
      '有 ${result.invalidSubSceneCount} 个分场记录格式错误，未导入。',
    if (result.invalidReviewEntryCount > 0)
      '有 ${result.invalidReviewEntryCount} 条审阅记录格式错误，未导入。',
    if (result.invalidDialogueOverrideCount > 0)
      '有 ${result.invalidDialogueOverrideCount} 条对白分类格式错误，未导入。',
    if (result.unresolvedStructureCount > 0) '存在未解析的结构，需要手动处理。',
  ];
  final authorSkippedMessage = result.authorSkippedAnnotationCount > 0
      ? '已按你的选择跳过 ${result.authorSkippedAnnotationCount} 条批注。'
      : null;
  final incomplete = issueMessages.isNotEmpty;
  final annotationSuffix = result.annotationCount > 0
      ? '、${result.annotationCount} 条批注'
      : '';
  final workbenchSuffix = [
    if (result.subSceneCount > 0) '${result.subSceneCount} 个分场',
    if (result.reviewEntryCount > 0) '${result.reviewEntryCount} 条审阅记录',
    if (result.dialogueOverrideCount > 0)
      '${result.dialogueOverrideCount} 条对白分类',
  ].join('、');
  final detailMessages = <String>[...issueMessages, ?authorSkippedMessage];
  if (issueMessages.isNotEmpty) {
    detailMessages.add('请保留原始备份。');
  }
  final message =
      '已导入《${result.project.title}》（${result.chapterCount} 章正文、${result.characterCount} 个人物、${result.worldNodeCount} 条设定$annotationSuffix'
      '${workbenchSuffix.isEmpty ? '' : '、$workbenchSuffix'}）'
      '${detailMessages.isEmpty ? '' : '。${detailMessages.join(' ')}'}';
  return (message: message, isError: incomplete);
}

class ProjectImportExportPage extends ConsumerStatefulWidget {
  const ProjectImportExportPage({super.key});

  static const titleKey = ValueKey<String>('project-import-export-title');
  static const exportZipButtonKey = ValueKey<String>(
    'project-export-markdown-zip-button',
  );
  static const exportSingleFileButtonKey = ValueKey<String>(
    'project-export-single-file-button',
  );
  static const exportOutputDirectoryFieldKey = ValueKey<String>(
    'export-output-directory-field',
  );
  static const exportBackupScopeCardKey = ValueKey<String>(
    'export-backup-scope-card',
  );
  static const statusMessageKey = ValueKey<String>(
    'project-import-export-status-message',
  );
  static const statusIconKey = ValueKey<String>(
    'project-import-export-status-icon',
  );
  static const progressBarKey = ValueKey<String>(
    'project-import-export-progress-bar',
  );
  static const progressPercentKey = ValueKey<String>(
    'project-import-export-progress-percent',
  );
  static const openImportedProjectButtonKey = ValueKey<String>(
    'project-import-export-open-imported-work',
  );

  @override
  ConsumerState<ProjectImportExportPage> createState() =>
      _ProjectImportExportPageState();
}

class _ProjectImportExportPageState
    extends ConsumerState<ProjectImportExportPage> {
  StandardExportFormat _selectedFormat = StandardExportFormat.markdown;
  StandardExportMode _selectedMode = StandardExportMode.manuscript;
  _ZipExportChapterScope _zipScope = _ZipExportChapterScope.all;
  _SingleFileExportChapterScope _singleFileScope =
      _SingleFileExportChapterScope.all;
  final Set<String> _zipSelectedSceneIds = <String>{};
  final Set<String> _singleFileSelectedSceneIds = <String>{};

  final ScrollController _exportScrollController = ScrollController();
  final ScrollController _importScrollController = ScrollController();
  final TextEditingController _exportDirectoryController =
      TextEditingController();
  final TextEditingController _externalPathController = TextEditingController();
  bool _busy = false;
  bool _progressActive = false;
  double? _progressFraction;
  String? _lastStatusMessage;
  bool _lastStatusIsError = false;
  bool _lastStatusIsCancelled = false;
  String? _lastImportedProjectId;

  @override
  void dispose() {
    _exportScrollController.dispose();
    _importScrollController.dispose();
    _exportDirectoryController.dispose();
    _externalPathController.dispose();
    super.dispose();
  }

  Future<String?> _resolveExportDirectory() async {
    final manualPath = _exportDirectoryController.text.trim();
    if (manualPath.isNotEmpty) {
      return manualPath;
    }
    return pickLocalExportDirectory();
  }

  void _setErrorStatus(String message) {
    if (!mounted) return;
    setState(() {
      _progressActive = false;
      _progressFraction = null;
      _lastStatusMessage = message;
      _lastStatusIsError = true;
      _lastStatusIsCancelled = false;
      _lastImportedProjectId = null;
    });
  }

  void _setCancelledStatus() {
    if (!mounted) return;
    const message = '已取消导入，未导入任何内容。';
    setState(() {
      _progressActive = false;
      _progressFraction = null;
      _lastStatusMessage = message;
      _lastStatusIsError = false;
      _lastStatusIsCancelled = true;
      _lastImportedProjectId = null;
    });
  }

  Future<void> _reportProgress(ImportExportProgress progress) async {
    if (!mounted) return;
    setState(() {
      _progressActive = true;
      _progressFraction = progress.fraction;
      _lastStatusMessage = progress.message;
      _lastStatusIsError = false;
      _lastStatusIsCancelled = false;
    });
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<void> _handleExportMarkdownZip() async {
    if (_busy) return;
    final workspace = ref.read(appWorkspaceStoreProvider);
    final selectedIds = _zipScope == _ZipExportChapterScope.selected
        ? workspace.scenes
              .where((scene) => _zipSelectedSceneIds.contains(scene.id))
              .map((scene) => scene.id)
              .toSet()
        : null;
    if (selectedIds != null && selectedIds.isEmpty) {
      _setErrorStatus('导出压缩包失败：请至少选择一个要导出的章节');
      return;
    }
    setState(() {
      _busy = true;
      _progressActive = false;
      _progressFraction = null;
      _lastStatusMessage = null;
      _lastStatusIsError = false;
      _lastStatusIsCancelled = false;
      _lastImportedProjectId = null;
    });
    try {
      final dirPath = await _resolveExportDirectory();
      if (dirPath == null || !mounted) return;
      final result = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: ref.read(appDraftStoreProvider),
        outputDirectory: Directory(dirPath),
        selectedSceneIds: selectedIds,
        quickMarkStore: ref.read(quickMarkStoreProvider),
        subSceneStore: ref.read(subSceneStoreProvider),
        dialogueSpeakerStore: ref.read(dialogueSpeakerStoreProvider),
        onProgress: _reportProgress,
      );
      if (!mounted) return;
      final message =
          '已导出《${result.bookTitle}》压缩包（${result.chapterCount} 章、共 ${result.fileCount} 个文件）：${result.zipPath}';
      setState(() {
        _progressActive = false;
        _progressFraction = null;
        _lastStatusMessage = message;
        _lastStatusIsError = false;
        _lastStatusIsCancelled = false;
      });
    } on LocalFilePickerException catch (error) {
      _setErrorStatus('导出压缩包失败：${error.message}');
    } on ProcessException catch (error) {
      _setErrorStatus('导出压缩包失败：无法调用系统工具（${error.executable}）：${error.message}');
    } on FileSystemException catch (error) {
      _setErrorStatus('导出压缩包失败：${error.message}');
    } on StateError catch (error) {
      _setErrorStatus('导出压缩包失败：${error.message}');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressActive = false;
          _progressFraction = null;
        });
      }
    }
  }

  Future<void> _handleExportSingleFile() async {
    if (_busy) return;
    final workspace = ref.read(appWorkspaceStoreProvider);
    final Set<String>? selectedIds;
    switch (_singleFileScope) {
      case _SingleFileExportChapterScope.all:
        selectedIds = null;
      case _SingleFileExportChapterScope.current:
        final current = workspace.currentSceneOrNull;
        if (current == null) {
          _setErrorStatus('导出单文件失败：当前没有选中的章节');
          return;
        }
        selectedIds = {current.id};
      case _SingleFileExportChapterScope.selected:
        final filtered = workspace.scenes
            .where((scene) => _singleFileSelectedSceneIds.contains(scene.id))
            .map((scene) => scene.id)
            .toSet();
        if (filtered.isEmpty) {
          _setErrorStatus('导出单文件失败：请至少选择一个要导出的章节');
          return;
        }
        selectedIds = filtered;
    }
    setState(() {
      _busy = true;
      _progressActive = false;
      _progressFraction = null;
      _lastStatusMessage = null;
      _lastStatusIsError = false;
      _lastStatusIsCancelled = false;
      _lastImportedProjectId = null;
    });
    try {
      final dirPath = await _resolveExportDirectory();
      if (dirPath == null || !mounted) return;
      final file = await exportProjectAsSingleFile(
        workspaceStore: workspace,
        draftStore: ref.read(appDraftStoreProvider),
        outputDirectory: Directory(dirPath),
        format: _selectedFormat,
        mode: _selectedMode,
        selectedSceneIds: selectedIds,
        onProgress: _reportProgress,
      );
      if (!mounted) return;
      final message = '已导出单文件：${file.path}';
      setState(() {
        _progressActive = false;
        _progressFraction = null;
        _lastStatusMessage = message;
        _lastStatusIsError = false;
        _lastStatusIsCancelled = false;
      });
    } on LocalFilePickerException catch (error) {
      _setErrorStatus('导出单文件失败：${error.message}');
    } on ProcessException catch (error) {
      _setErrorStatus('导出单文件失败：无法调用系统工具（${error.executable}）：${error.message}');
    } on FileSystemException catch (error) {
      _setErrorStatus('导出单文件失败：${error.message}');
    } on StateError catch (error) {
      _setErrorStatus('导出单文件失败：${error.message}');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressActive = false;
          _progressFraction = null;
        });
      }
    }
  }

  Future<void> _pickAndImportExternal({required bool pickFolder}) async {
    try {
      final paths = await pickLocalImportPaths(pickFolder: pickFolder);
      if (paths.isEmpty || !mounted) return;
      _externalPathController.text = paths.first;
      await _previewAndImportPaths(paths);
    } on LocalFilePickerException catch (error) {
      _setErrorStatus('选择导入文件失败：${error.message}');
    } on ProcessException catch (error) {
      _setErrorStatus(
        '选择导入文件失败：无法调用系统工具（${error.executable}）：${error.message}',
      );
    }
  }

  Future<void> _previewAndImportFromPathInput() async {
    final raw = _externalPathController.text.trim();
    if (raw.isEmpty) {
      _setErrorStatus('请先选择 .zip / 文件 / 文件夹，或粘贴本地路径');
      return;
    }
    await _previewAndImportPaths([raw]);
  }

  Future<void> _previewAndImportPaths(List<String> paths) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _progressActive = false;
      _progressFraction = null;
      _lastStatusMessage = '正在读取文件并生成导入预览…';
      _lastStatusIsError = false;
      _lastStatusIsCancelled = false;
      _lastImportedProjectId = null;
    });
    try {
      final ExternalImportPlan initialPlan;
      try {
        initialPlan = await prepareExternalImportFromPaths(
          paths,
          onProgress: _reportProgress,
        );
      } on ProcessException catch (error) {
        _setErrorStatus(
          '读取导入文件失败：无法调用系统工具（${error.executable}）：${error.message}',
        );
        return;
      } on FileSystemException catch (error) {
        _setErrorStatus('读取导入文件失败：${error.message}');
        return;
      } catch (error) {
        _setErrorStatus('读取导入文件失败：$error');
        return;
      }
      if (!mounted) return;
      if (initialPlan.items.isEmpty && initialPlan.unreadableFiles.isEmpty) {
        const message = '未找到可导入的 .md 或 .txt 文稿内容';
        setState(() {
          _progressActive = false;
          _progressFraction = null;
          _lastStatusMessage = message;
          _lastStatusIsError = true;
          _lastStatusIsCancelled = false;
        });
        return;
      }
      setState(() {
        _progressActive = false;
        _progressFraction = null;
        _lastStatusMessage = null;
        _lastStatusIsError = false;
        _lastStatusIsCancelled = false;
      });
      final confirmed = await showExternalImportPreviewDialog(
        context,
        initialPlan: initialPlan,
      );
      if (!mounted) return;
      if (confirmed == null) {
        _setCancelledStatus();
        return;
      }
      var planToApply = confirmed;
      final ambiguousPlacements = findAmbiguousAnnotationPlacements(
        planToApply,
      );
      if (ambiguousPlacements.isNotEmpty) {
        final selections = await showImportedAnnotationPlacementDialog(
          context,
          prompts: ambiguousPlacements,
        );
        if (!mounted) return;
        if (selections == null) {
          _setCancelledStatus();
          return;
        }
        planToApply = planToApply.copyWith(
          annotationPlacementSelections: selections,
        );
      }
      final workspaceStore = ref.read(appWorkspaceStoreProvider);
      final ExternalImportResult result;
      try {
        result = await applyExternalImportPlan(
          plan: planToApply,
          workspaceStore: workspaceStore,
          draftStore: ref.read(appDraftStoreProvider),
          quickMarkStore: ref.read(quickMarkStoreProvider),
          subSceneStore: ref.read(subSceneStoreProvider),
          dialogueSpeakerStore: ref.read(dialogueSpeakerStoreProvider),
          onProgress: _reportProgress,
        );
      } on ProcessException catch (error) {
        _setErrorStatus(
          '保存导入内容失败：无法调用系统工具（${error.executable}）：${error.message}',
        );
        return;
      } on FileSystemException catch (error) {
        _setErrorStatus('保存导入内容失败：${error.message}');
        return;
      } catch (error) {
        _setErrorStatus('保存导入内容失败，部分内容可能已写入：$error');
        return;
      }
      if (!mounted) return;
      final outcome = formatExternalImportOutcome(
        result: result,
        unreadableFileCount: planToApply.unreadableFiles.length,
      );
      setState(() {
        _progressActive = false;
        _progressFraction = null;
        _lastStatusMessage = outcome.message;
        _lastStatusIsError = outcome.isError;
        _lastStatusIsCancelled = false;
        _lastImportedProjectId = result.project.id;
      });
      if (!outcome.isError &&
          workspaceStore.currentProjectId == result.project.id) {
        await AppNavigator.push(context, AppRoutes.workbench);
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressActive = false;
          _progressFraction = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final workspace = ref.watch(appWorkspaceStoreProvider);
    final currentProject = workspace.currentProjectOrNull;
    final statusColor = _lastStatusIsError
        ? appDangerColor
        : _progressActive
        ? theme.colorScheme.primary
        : _lastStatusIsCancelled
        ? palette.secondaryText
        : appSuccessColor;

    return DesktopShellFrame(
      header: const DesktopHeaderBar(
        title: '导入与导出',
        titleKey: ProjectImportExportPage.titleKey,
        subtitle: '默认导出为格式化 Markdown 压缩包 (.zip)，支持导入 .zip、文件夹及多个 .md / .txt 文件',
        showBackButton: true,
      ),
      body: Column(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Container(
                    decoration: appPanelDecoration(context),
                    padding: const EdgeInsets.all(20),
                    child: _buildExportPanel(
                      context,
                      theme,
                      palette,
                      currentProject?.title,
                      workspace.scenes,
                      workspace.currentSceneOrNull,
                      workspace.characters.length,
                      workspace.worldNodes.length,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Container(
                    decoration: appPanelDecoration(context),
                    padding: const EdgeInsets.all(20),
                    child: _buildImportPanel(context, theme, palette),
                  ),
                ),
              ],
            ),
          ),
          if (_lastStatusMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.08),
                borderRadius: AppDesignTokens.borderRadiusMedium,
                border: Border.all(color: statusColor.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        key: ProjectImportExportPage.statusIconKey,
                        _lastStatusIsError
                            ? Icons.error_outline
                            : _progressActive
                            ? Icons.hourglass_top_rounded
                            : _lastStatusIsCancelled
                            ? Icons.info_outline
                            : Icons.check_circle_outline,
                        size: 18,
                        color: statusColor,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _lastStatusMessage!,
                          key: ProjectImportExportPage.statusMessageKey,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      if (_progressActive && _progressFraction != null) ...[
                        const SizedBox(width: 12),
                        Text(
                          '${(_progressFraction! * 100).round()}%',
                          key: ProjectImportExportPage.progressPercentKey,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: statusColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (_progressActive) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        key: ProjectImportExportPage.progressBarKey,
                        value: _progressFraction,
                        minHeight: 6,
                        backgroundColor: theme.colorScheme.primary.withValues(
                          alpha: 0.12,
                        ),
                      ),
                    ),
                  ],
                  if (_lastImportedProjectId != null &&
                      workspace.currentProjectId == _lastImportedProjectId &&
                      !_progressActive) ...[
                    const SizedBox(height: 8),
                    OutlinedButton(
                      key: ProjectImportExportPage.openImportedProjectButtonKey,
                      onPressed: () =>
                          AppNavigator.push(context, AppRoutes.workbench),
                      child: const Text('打开已导入作品'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
      statusBar: DesktopStatusStrip(
        leftText: currentProject == null
            ? '当前未打开作品，可直接导入外部文稿'
            : '当前作品：《${currentProject.title}》',
        rightText: '支持 .zip / 文件夹 / .md / .txt',
      ),
    );
  }

  Widget _buildExportPanel(
    BuildContext context,
    ThemeData theme,
    DesktopPalette palette,
    String? projectTitle,
    List<SceneRecord> scenes,
    SceneRecord? currentScene,
    int characterCount,
    int worldNodeCount,
  ) {
    final canExport = projectTitle != null && !_busy;
    final chapterCount = scenes.length;
    return AppPremiumScrollbar(
      controller: _exportScrollController,
      child: SingleChildScrollView(
        controller: _exportScrollController,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('导出作品', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              projectTitle == null
                  ? '当前没有打开的作品。请先创建或导入作品后再导出。'
                  : '当前作品：《$projectTitle》（$chapterCount 章正文 · $characterCount 个人物 · $worldNodeCount 条设定）',
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.secondaryText,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              decoration: appPanelDecoration(context, color: palette.subtle),
              child: Theme(
                data: theme.copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  key: ProjectImportExportPage.exportBackupScopeCardKey,
                  initiallyExpanded: false,
                  tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                  childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  shape: const Border(),
                  collapsedShape: const Border(),
                  title: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '导出与备份范围',
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                    ],
                  ),
                  subtitle: Text(
                    '当前作品会导出到你选择的文件夹，不会改动本机数据。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.secondaryText,
                    ),
                  ),
                  children: [
                    Text(
                      '· Markdown 压缩包：包含大纲、人物设定、细纲、设定资料、正文、批注与作品资料（分场、审阅记录、对白分类和结构信息），可重新导入恢复这些记录；不包含 AI 对话、生成记录和版本历史。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.secondaryText,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '· 单文件：仅正文包含作品标题、稿件信息、目录和正文；完整作品额外包含人物、设定和章节摘要（纯文本格式仅含作品信息与正文）。两种范围都不包含批注、版本历史、AI 对话和生成记录。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.secondaryText,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '· 自动备份：不会定时执行，只在删除作品前自动创建；整库备份位于应用数据目录的 backups 文件夹，包含所有作品、设置、批注、版本历史、AI 对话和生成记录，最多保留最近 10 份，只能整库恢复。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.secondaryText,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: ProjectImportExportPage.exportOutputDirectoryFieldKey,
              controller: _exportDirectoryController,
              decoration: const InputDecoration(
                labelText: '导出目录',
                hintText: '可选：直接输入路径（留空则弹出系统目录选择）',
                isDense: true,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: appPanelDecoration(context, color: palette.elevated),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.folder_zip_outlined,
                        size: 20,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '格式化 Markdown 压缩包 (.zip)',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.12,
                          ),
                          borderRadius: AppDesignTokens.borderRadiusSmall,
                        ),
                        child: Text(
                          '默认推荐',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '自动整理为清晰可读的 Markdown 文件夹并打包为 .zip，解压即可阅读；重新导入可恢复批注与作品资料。不包含 AI 对话、生成记录和版本历史。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.secondaryText,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text('章节范围', style: theme.textTheme.bodySmall),
                  const SizedBox(height: 4),
                  ImportExportFormatDropdown<_ZipExportChapterScope>(
                    title: '选择压缩包章节范围',
                    value: _zipScope,
                    items: const [
                      (_ZipExportChapterScope.all, '全部章节'),
                      (_ZipExportChapterScope.selected, '选定章节'),
                    ],
                    onChanged: (v) => setState(() => _zipScope = v),
                  ),
                  if (_zipScope == _ZipExportChapterScope.selected &&
                      scenes.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _buildChapterSelectionChips(
                      theme: theme,
                      scenes: scenes,
                      selectedIds: _zipSelectedSceneIds,
                      keyPrefix: 'zip-chapter-chip',
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: ProjectImportExportPage.exportZipButtonKey,
                      onPressed: canExport ? _handleExportMarkdownZip : null,
                      icon: const Icon(Icons.archive_outlined, size: 18),
                      label: const Text('导出 Markdown 压缩包 (.zip)'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: appPanelDecoration(context, color: palette.subtle),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('导出为单个文件', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('格式', style: theme.textTheme.bodySmall),
                            const SizedBox(height: 4),
                            ImportExportFormatDropdown<StandardExportFormat>(
                              title: '选择导出格式',
                              value: _selectedFormat,
                              items: const [
                                (
                                  StandardExportFormat.markdown,
                                  'Markdown (.md)',
                                ),
                                (StandardExportFormat.plainText, '纯文本 (.txt)'),
                                (StandardExportFormat.html, '网页 (.html)'),
                              ],
                              onChanged: (v) =>
                                  setState(() => _selectedFormat = v),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('内容范围', style: theme.textTheme.bodySmall),
                            const SizedBox(height: 4),
                            ImportExportFormatDropdown<StandardExportMode>(
                              title: '选择内容范围',
                              value: _selectedMode,
                              items: const [
                                (StandardExportMode.manuscript, '仅正文'),
                                (StandardExportMode.fullProject, '完整作品'),
                              ],
                              onChanged: (v) =>
                                  setState(() => _selectedMode = v),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text('章节范围', style: theme.textTheme.bodySmall),
                  const SizedBox(height: 4),
                  ImportExportFormatDropdown<_SingleFileExportChapterScope>(
                    title: '选择单文件章节范围',
                    value: _singleFileScope,
                    items: [
                      const (_SingleFileExportChapterScope.all, '全部章节'),
                      (
                        _SingleFileExportChapterScope.current,
                        currentScene == null
                            ? '当前章'
                            : '当前章（${currentScene.title}）',
                      ),
                      const (_SingleFileExportChapterScope.selected, '选定章节'),
                    ],
                    onChanged: (v) => setState(() => _singleFileScope = v),
                  ),
                  if (_singleFileScope ==
                          _SingleFileExportChapterScope.selected &&
                      scenes.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _buildChapterSelectionChips(
                      theme: theme,
                      scenes: scenes,
                      selectedIds: _singleFileSelectedSceneIds,
                      keyPrefix: 'single-chapter-chip',
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: ProjectImportExportPage.exportSingleFileButtonKey,
                      onPressed: canExport ? _handleExportSingleFile : null,
                      icon: const Icon(Icons.description_outlined, size: 18),
                      label: const Text('导出单文件'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChapterSelectionChips({
    required ThemeData theme,
    required List<SceneRecord> scenes,
    required Set<String> selectedIds,
    required String keyPrefix,
  }) {
    final validSelectedCount = scenes
        .where((scene) => selectedIds.contains(scene.id))
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '已选 $validSelectedCount / ${scenes.length} 章',
              style: theme.textTheme.labelSmall,
            ),
            const Spacer(),
            TextButton(
              onPressed: () => setState(() {
                selectedIds
                  ..clear()
                  ..addAll(scenes.map((scene) => scene.id));
              }),
              child: const Text('全选'),
            ),
            TextButton(
              onPressed: () => setState(selectedIds.clear),
              child: const Text('清空'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ConstrainedBox(
          key: ValueKey<String>('$keyPrefix-scroll'),
          constraints: const BoxConstraints(maxHeight: 200),
          child: SingleChildScrollView(
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < scenes.length; i++)
                  FilterChip(
                    key: ValueKey<String>('$keyPrefix-${scenes[i].id}'),
                    label: Text(
                      scenes[i].title.trim().isEmpty
                          ? '第 ${i + 1} 章'
                          : scenes[i].title.trim(),
                    ),
                    selected: selectedIds.contains(scenes[i].id),
                    onSelected: (selected) => setState(() {
                      if (selected) {
                        selectedIds.add(scenes[i].id);
                      } else {
                        selectedIds.remove(scenes[i].id);
                      }
                    }),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildImportPanel(
    BuildContext context,
    ThemeData theme,
    DesktopPalette palette,
  ) {
    return AppPremiumScrollbar(
      controller: _importScrollController,
      child: SingleChildScrollView(
        controller: _importScrollController,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('导入作品', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              '支持导入 .zip 压缩包、整套作品文件夹，以及多个 .md / .txt 文件。导入前会先展示识别结果供你核对或调整分类。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.secondaryText,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                FilledButton.icon(
                  key: const ValueKey<String>('external-import-pick-files'),
                  onPressed: _busy
                      ? null
                      : () => _pickAndImportExternal(pickFolder: false),
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: const Text('选择文件 (.zip / .md / .txt)'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('external-import-pick-folder'),
                  onPressed: _busy
                      ? null
                      : () => _pickAndImportExternal(pickFolder: true),
                  icon: const Icon(Icons.folder_open_outlined, size: 18),
                  label: const Text('选择文件夹'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('external-import-path-field'),
                    controller: _externalPathController,
                    decoration: const InputDecoration(
                      labelText: '导入路径',
                      hintText: '也可直接粘贴 .zip、文件或文件夹路径',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  key: const ValueKey<String>('external-import-preview-button'),
                  onPressed: _busy ? null : _previewAndImportFromPathInput,
                  child: const Text('识别并导入'),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: appPanelDecoration(context, color: palette.subtle),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('自动分类规则', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Text(
                    '• 文件名含「大纲 / 总纲 / 卷纲」→ 自动归入大纲\n'
                    '• 文件名含「细纲 / 分场 / 节拍」→ 自动归入细纲\n'
                    '• 文件名含「人物 / 角色 / 人设」→ 自动拆分为人物卡\n'
                    '• 文件名含「设定 / 世界观 / 资料」→ 自动归入设定资料\n'
                    '• 其余文件（或 正文/ 目录下文件）→ 自动按章切分导入正文',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.secondaryText,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/navigation/app_navigator.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/app_scrollbar.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../data/external_document_importer.dart';
import '../data/local_file_picker.dart';
import '../data/markdown_zip_exporter.dart';
import '../data/standard_format_exporter.dart';
import 'external_import_preview_dialog.dart';
import 'import_export_components.dart';

class ProjectImportExportPage extends ConsumerStatefulWidget {
  const ProjectImportExportPage({super.key});

  static const titleKey = ValueKey<String>('project-import-export-title');
  static const exportZipButtonKey = ValueKey<String>(
    'project-export-markdown-zip-button',
  );
  static const exportSingleFileButtonKey = ValueKey<String>(
    'project-export-single-file-button',
  );

  @override
  ConsumerState<ProjectImportExportPage> createState() =>
      _ProjectImportExportPageState();
}

class _ProjectImportExportPageState
    extends ConsumerState<ProjectImportExportPage> {
  StandardExportFormat _selectedFormat = StandardExportFormat.markdown;
  StandardExportMode _selectedMode = StandardExportMode.manuscript;

  final ScrollController _exportScrollController = ScrollController();
  final ScrollController _importScrollController = ScrollController();
  final TextEditingController _externalPathController = TextEditingController();
  bool _busy = false;
  String? _lastStatusMessage;
  bool _lastStatusIsError = false;

  @override
  void dispose() {
    _exportScrollController.dispose();
    _importScrollController.dispose();
    _externalPathController.dispose();
    super.dispose();
  }

  Future<void> _handleExportMarkdownZip() async {
    if (_busy) return;
    final dirPath = await pickLocalExportDirectory();
    if (dirPath == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final result = await exportProjectAsMarkdownZip(
        workspaceStore: ref.read(appWorkspaceStoreProvider),
        draftStore: ref.read(appDraftStoreProvider),
        outputDirectory: Directory(dirPath),
      );
      if (!mounted) return;
      final message =
          '已导出《${result.bookTitle}》压缩包（${result.chapterCount} 章、共 ${result.fileCount} 个文件）：${result.zipPath}';
      setState(() {
        _lastStatusMessage = message;
        _lastStatusIsError = false;
      });
    } on FileSystemException catch (error) {
      if (!mounted) return;
      setState(() {
        _lastStatusMessage = '导出压缩包失败：${error.message}';
        _lastStatusIsError = true;
      });
    } on StateError catch (error) {
      if (!mounted) return;
      setState(() {
        _lastStatusMessage = '导出压缩包失败：${error.message}';
        _lastStatusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleExportSingleFile() async {
    if (_busy) return;
    final dirPath = await pickLocalExportDirectory();
    if (dirPath == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final file = await exportProjectAsSingleFile(
        workspaceStore: ref.read(appWorkspaceStoreProvider),
        draftStore: ref.read(appDraftStoreProvider),
        outputDirectory: Directory(dirPath),
        format: _selectedFormat,
        mode: _selectedMode,
      );
      if (!mounted) return;
      final message = '已导出单文件：${file.path}';
      setState(() {
        _lastStatusMessage = message;
        _lastStatusIsError = false;
      });
    } on FileSystemException catch (error) {
      if (!mounted) return;
      setState(() {
        _lastStatusMessage = '导出单文件失败：${error.message}';
        _lastStatusIsError = true;
      });
    } on StateError catch (error) {
      if (!mounted) return;
      setState(() {
        _lastStatusMessage = '导出单文件失败：${error.message}';
        _lastStatusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickAndImportExternal({required bool pickFolder}) async {
    final paths = await pickLocalImportPaths(pickFolder: pickFolder);
    if (paths.isEmpty || !mounted) return;
    _externalPathController.text = paths.first;
    await _previewAndImportPaths(paths);
  }

  Future<void> _previewAndImportFromPathInput() async {
    final raw = _externalPathController.text.trim();
    if (raw.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先选择 .zip / 文件 / 文件夹，或粘贴本地路径')),
      );
      return;
    }
    await _previewAndImportPaths([raw]);
  }

  Future<void> _previewAndImportPaths(List<String> paths) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final initialPlan = await prepareExternalImportFromPaths(paths);
      if (!mounted) return;
      if (initialPlan.items.isEmpty) {
        const message = '未找到可导入的 .md 或 .txt 文稿内容';
        setState(() {
          _lastStatusMessage = message;
          _lastStatusIsError = true;
        });
        return;
      }
      final confirmed = await showExternalImportPreviewDialog(
        context,
        initialPlan: initialPlan,
      );
      if (confirmed == null || !mounted) return;
      final result = await applyExternalImportPlan(
        plan: confirmed,
        workspaceStore: ref.read(appWorkspaceStoreProvider),
        draftStore: ref.read(appDraftStoreProvider),
      );
      if (!mounted) return;
      final message =
          '已导入《${result.project.title}》（${result.chapterCount} 章正文、${result.characterCount} 个人物、${result.worldNodeCount} 条设定）';
      setState(() {
        _lastStatusMessage = message;
        _lastStatusIsError = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      await AppNavigator.push(context, AppRoutes.workbench);
    } on FileSystemException catch (error) {
      if (!mounted) return;
      setState(() {
        _lastStatusMessage = '读取导入文件失败：${error.message}';
        _lastStatusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final workspace = ref.watch(appWorkspaceStoreProvider);
    final currentProject = workspace.currentProjectOrNull;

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
                      workspace.scenes.length,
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
                color: (_lastStatusIsError ? appDangerColor : appSuccessColor)
                    .withValues(alpha: 0.08),
                borderRadius: AppDesignTokens.borderRadiusMedium,
                border: Border.all(
                  color: (_lastStatusIsError ? appDangerColor : appSuccessColor)
                      .withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _lastStatusIsError
                        ? Icons.error_outline
                        : Icons.check_circle_outline,
                    size: 18,
                    color: _lastStatusIsError
                        ? appDangerColor
                        : appSuccessColor,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _lastStatusMessage!,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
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
    int chapterCount,
    int characterCount,
    int worldNodeCount,
  ) {
    final canExport = projectTitle != null && !_busy;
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
                    '自动整理为清晰可读的 Markdown 文件夹并打包为 .zip：包含 大纲.md、人物设定.md、设定资料.md 与 正文/第01章_….md，解压即可阅读，也可随时原样导回。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.secondaryText,
                      height: 1.5,
                    ),
                  ),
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

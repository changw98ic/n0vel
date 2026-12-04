import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/llm/pi/pi_sidecar_client.dart';
import '../../../app/state/app_settings_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../workbench/data/workbench_ai_controller.dart';

class NewWorkCreationResult {
  const NewWorkCreationResult({
    required this.title,
    required this.genre,
    required this.summary,
    required this.scenes,
    required this.characters,
    required this.worldNodes,
    this.isQuickDraft = false,
  });

  final String title;
  final String genre;
  final String summary;
  final List<({String chapterLabel, String title, String summary})> scenes;
  final List<({String name, String role, String summary})> characters;
  final List<({String title, String type, String summary})> worldNodes;
  final bool isQuickDraft;
}

enum _CreationMode { fullWork, quickDraft }

Future<NewWorkCreationResult?> showNewWorkWizardDialog({
  required BuildContext context,
  required AppSettingsStore settingsStore,
  PiSidecarClient? piSidecarClient,
  Key? titleFieldKey,
}) {
  return showDialog<NewWorkCreationResult>(
    context: context,
    barrierLabel: '关闭',
    builder: (dialogContext) => _NewWorkWizardDialog(
      settingsStore: settingsStore,
      piSidecarClient: piSidecarClient,
      titleFieldKey: titleFieldKey,
    ),
  );
}

class _NewWorkWizardDialog extends StatefulWidget {
  const _NewWorkWizardDialog({
    required this.settingsStore,
    required this.piSidecarClient,
    this.titleFieldKey,
  });

  final AppSettingsStore settingsStore;
  final PiSidecarClient? piSidecarClient;
  final Key? titleFieldKey;

  @override
  State<_NewWorkWizardDialog> createState() => _NewWorkWizardDialogState();
}

class _NewWorkWizardDialogState extends State<_NewWorkWizardDialog> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _genreController = TextEditingController();
  final TextEditingController _premiseController = TextEditingController();
  final TextEditingController _feedbackController = TextEditingController();

  _CreationMode _mode = _CreationMode.fullWork;
  PiCoCreateWorkPlan? _plan;
  bool _generating = false;
  String? _error;
  Timer? _progressTimer;
  int _progressTicks = 0;

  @override
  void dispose() {
    _progressTimer?.cancel();
    _titleController.dispose();
    _genreController.dispose();
    _premiseController.dispose();
    _feedbackController.dispose();
    super.dispose();
  }

  PiProviderConfig _providerConfig() {
    final s = widget.settingsStore.snapshot;
    if (s.aiConnectionMode == AiConnectionMode.byok &&
        widget.settingsStore.hasAnyReadyConfiguration &&
        !widget.settingsStore.hasPersistenceIssue) {
      return PiProviderConfig(
        provider: s.providerName.trim().toLowerCase(),
        model: s.model.trim(),
        apiKey: s.apiKey.trim(),
        baseUrl: s.baseUrl.trim(),
      );
    }
    return const PiProviderConfig(usePiAuth: true);
  }

  Future<void> _generateWithAi() async {
    final title = _titleController.text.trim();
    final premise = _premiseController.text.trim();
    if (title.isEmpty && premise.isEmpty) {
      setState(() => _error = '请先输入书名或故事灵感。');
      return;
    }
    final settings = widget.settingsStore;
    final snap = settings.snapshot;
    final client = widget.piSidecarClient;
    final hasReadySettings =
        settings.hasAnyReadyConfiguration && !settings.hasPersistenceIssue;
    final usePiForByok =
        snap.aiConnectionMode == AiConnectionMode.byok &&
        hasReadySettings &&
        client != null &&
        client.isSupported;
    final useSettingsCompletion = hasReadySettings;
    if (!usePiForByok && !useSettingsCompletion) {
      final hasPartialByok =
          snap.baseUrl.trim().isNotEmpty ||
          snap.model.trim().isNotEmpty ||
          snap.apiKey.trim().isNotEmpty;
      if (snap.aiConnectionMode != AiConnectionMode.byok ||
          hasPartialByok ||
          client == null ||
          !client.isSupported) {
        setState(() => _error = '请先在设置中完成当前 AI 连接配置，或直接创建作品。');
        return;
      }
      final health = await client.health();
      if (!mounted) return;
      if (!health.available || health.availableModels.isEmpty) {
        setState(() => _error = '请先在设置中配置 AI 连接，或直接创建作品。');
        return;
      }
    }
    _progressTimer?.cancel();
    _progressTicks = 0;
    _progressTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() => _progressTicks++);
    });
    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      final PiCoCreateWorkPlan plan;
      if (usePiForByok) {
        plan = await client.coCreateWork(
          title: title,
          genre: _genreController.text.trim(),
          premise: premise,
          feedback: _feedbackController.text.trim(),
          previousPlan: _plan,
          providerConfig: _providerConfig(),
        );
      } else if (useSettingsCompletion) {
        plan = await WorkbenchAiController.coCreateWorkViaSettings(
          settingsStore: settings,
          title: title,
          genre: _genreController.text.trim(),
          premise: premise,
          feedback: _feedbackController.text.trim(),
          previousPlan: _plan,
        );
      } else {
        plan = await client!.coCreateWork(
          title: title,
          genre: _genreController.text.trim(),
          premise: premise,
          feedback: _feedbackController.text.trim(),
          previousPlan: _plan,
          providerConfig: _providerConfig(),
        );
      }
      if (!mounted) return;
      if (!plan.isValid) {
        setState(() => _error = 'AI 返回的企划为空，请补充灵感后重试。');
        return;
      }
      _feedbackController.clear();
      setState(() => _plan = plan);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      _progressTimer?.cancel();
      if (mounted) {
        setState(() => _generating = false);
      }
    }
  }

  void _submit() {
    if (_mode == _CreationMode.quickDraft) {
      final now = DateTime.now();
      final fallbackTitle =
          '草稿 ${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final title = _titleController.text.trim().isEmpty
          ? fallbackTitle
          : _titleController.text.trim();
      Navigator.of(context).pop(
        NewWorkCreationResult(
          title: title,
          genre: '草稿',
          summary: '',
          scenes: const [],
          characters: const [],
          worldNodes: const [],
          isQuickDraft: true,
        ),
      );
      return;
    }
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _error = '请输入作品名称。');
      return;
    }
    final plan = _plan;
    Navigator.of(context).pop(
      NewWorkCreationResult(
        title: title,
        genre: _genreController.text.trim().isEmpty
            ? '长篇'
            : _genreController.text.trim(),
        summary: plan != null && plan.summary.isNotEmpty
            ? plan.summary
            : _premiseController.text.trim(),
        scenes: plan?.scenes ?? const [],
        characters: plan?.characters ?? const [],
        worldNodes: plan?.worldNodes ?? const [],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final plan = _plan;

    return Dialog(
      backgroundColor: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDesignTokens.radiusLarge),
        side: BorderSide(color: palette.borderStrong),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(AppDesignTokens.space24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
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
                      '新建作品',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: AppDesignTokens.weightBold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SegmentedButton<_CreationMode>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  foregroundColor: palette.foregroundPrimary,
                  selectedForegroundColor: palette.foregroundPrimary,
                  backgroundColor: palette.canvas,
                  selectedBackgroundColor: palette.subtle,
                  side: BorderSide(color: palette.border),
                ),
                segments: const [
                  ButtonSegment(
                    value: _CreationMode.fullWork,
                    label: Text('完整开书'),
                  ),
                  ButtonSegment(
                    value: _CreationMode.quickDraft,
                    label: Text('仅创建草稿'),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: _generating
                    ? null
                    : (selection) => setState(() {
                        _mode = selection.single;
                        _error = null;
                      }),
              ),
              const SizedBox(height: 16),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_mode == _CreationMode.quickDraft) ...[
                        TextField(
                          key: widget.titleFieldKey,
                          controller: _titleController,
                          autofocus: true,
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => _submit(),
                          decoration: const InputDecoration(
                            labelText: '草稿标题（选填）',
                            hintText: '留空默认以今天日期命名，直接进入写作台',
                          ),
                        ),
                      ] else ...[
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextField(
                                key: widget.titleFieldKey,
                                controller: _titleController,
                                autofocus: true,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: '作品名称',
                                  hintText: '输入书名',
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                controller: _genreController,
                                decoration: const InputDecoration(
                                  labelText: '题材',
                                  hintText: '悬疑 / 科幻 / 历史',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _premiseController,
                          minLines: 3,
                          maxLines: 4,
                          textAlignVertical: TextAlignVertical.top,
                          decoration: const InputDecoration(
                            labelText: '故事灵感',
                            alignLabelWithHint: true,
                            hintText: '核心冲突、主角或设定（选填）',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            OutlinedButton.icon(
                              onPressed: _generating ? null : _generateWithAi,
                              icon: const Icon(
                                Icons.auto_awesome_outlined,
                                size: 16,
                              ),
                              label: Text(
                                _generating
                                    ? '共创中…'
                                    : (plan == null ? 'AI 共创大纲与设定' : '重新生成'),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (_generating) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: palette.elevated,
                            borderRadius: AppDesignTokens.borderRadiusMedium,
                            border: Border.all(
                              color: appImpastoVermilion.withValues(
                                alpha: 0.45,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              AnimatedOpacity(
                                opacity: _progressTicks.isEven ? 1.0 : 0.35,
                                duration: const Duration(milliseconds: 350),
                                child: Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    color: appImpastoVermilion,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '正在等待 AI 生成企划…',
                                  style: theme.textTheme.labelMedium,
                                ),
                              ),
                              Text(
                                '${_progressTicks ~/ 2}s',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: palette.tertiaryText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          _error!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: palette.danger,
                          ),
                        ),
                      ],
                      if (plan != null) ...[
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: palette.canvas,
                            borderRadius: BorderRadius.circular(
                              AppDesignTokens.radiusMedium,
                            ),
                            border: Border.all(color: palette.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (plan.summary.isNotEmpty) ...[
                                Text(
                                  '故事梗概',
                                  style: theme.textTheme.labelMedium,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  plan.summary,
                                  style: theme.textTheme.bodySmall,
                                ),
                                const SizedBox(height: 12),
                              ],
                              if (plan.scenes.isNotEmpty) ...[
                                Text(
                                  '初始大纲（${plan.scenes.length} 章）',
                                  style: theme.textTheme.labelMedium,
                                ),
                                const SizedBox(height: 6),
                                for (final s in plan.scenes)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      '· ${s.chapterLabel} ${s.title}：${s.summary}',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                                const SizedBox(height: 10),
                              ],
                              if (plan.characters.isNotEmpty) ...[
                                Text(
                                  '核心角色（${plan.characters.length} 位）',
                                  style: theme.textTheme.labelMedium,
                                ),
                                const SizedBox(height: 6),
                                for (final c in plan.characters)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      '· ${c.name}（${c.role}）：${c.summary}',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                                const SizedBox(height: 10),
                              ],
                              if (plan.worldNodes.isNotEmpty) ...[
                                Text(
                                  '世界观设定（${plan.worldNodes.length} 条）',
                                  style: theme.textTheme.labelMedium,
                                ),
                                const SizedBox(height: 6),
                                for (final w in plan.worldNodes)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      '· ${w.title}（${w.type}）：${w.summary}',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _feedbackController,
                                decoration: const InputDecoration(
                                  isDense: true,
                                  hintText: '不满意？告诉 AI 怎么调整大纲或人设…',
                                ),
                                onSubmitted: (_) => _generateWithAi(),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: _generating ? null : _generateWithAi,
                              child: const Text('调整'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed:
                        _generating ||
                            (_mode == _CreationMode.fullWork &&
                                _titleController.text.trim().isEmpty)
                        ? null
                        : _submit,
                    child: Text(
                      _mode == _CreationMode.quickDraft
                          ? '立即开写'
                          : (plan != null ? '带设定创建并进入写作' : '创建作品'),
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
}

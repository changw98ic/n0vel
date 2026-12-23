import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/navigation/app_navigator.dart';
import '../../../app/state/app_workspace_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/app_empty_state.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../workbench/presentation/workbench_types.dart';
import '../data/style_calibrator.dart';

class ReferenceMaterialsPage extends ConsumerStatefulWidget {
  const ReferenceMaterialsPage({super.key});

  static const calibrateButtonKey = ValueKey<String>(
    'style-calibrate-from-prose-button',
  );
  static const createManualButtonKey = ValueKey<String>(
    'style-create-manual-button',
  );

  @override
  ConsumerState<ReferenceMaterialsPage> createState() =>
      _ReferenceMaterialsPageState();
}

class _ReferenceMaterialsPageState
    extends ConsumerState<ReferenceMaterialsPage> {
  bool _calibrating = false;
  String? _statusMessage;

  Future<void> _calibrateFromProse() async {
    if (_calibrating) return;
    setState(() => _calibrating = true);
    try {
      final workspace = ref.read(appWorkspaceStoreProvider);
      final draftStore = ref.read(appDraftStoreProvider);
      final project = workspace.currentProjectOrNull;
      if (project == null) {
        setState(() => _statusMessage = '请先打开一部作品后再校准文风。');
        return;
      }
      final eligibleScenes = workspace.scenes
          .where((scene) => scene.writingStatus.isStyleCalibrationEligible)
          .toList();
      final excludedAiCount = workspace.scenes
          .where((scene) => scene.writingStatus == SceneWritingStatus.aiDraft)
          .length;
      if (eligibleScenes.isEmpty) {
        setState(
          () => _statusMessage =
              '暂无可用于校准的作者正文。系统会自动排除纯 AI 初稿与空大纲，请先手写或修改精校任意一章正文后再校准。',
        );
        return;
      }
      final buffer = StringBuffer();
      var usedSceneCount = 0;
      for (final scene in eligibleScenes) {
        final text = await draftStore.readTextForScope(
          '${project.id}::${scene.id}',
        );
        if (text.trim().isNotEmpty) {
          buffer.writeln(text.trim());
          buffer.writeln();
          usedSceneCount++;
        }
      }
      if (!mounted) return;
      final combined = buffer.toString().trim();
      final metrics = analyzeProseStyle(combined);
      if (metrics.charCount < 80) {
        setState(
          () => _statusMessage =
              '当前作者正文仅 ${metrics.charCount} 字，建议至少写完或精校 80 字以上后再校准文风。',
        );
        return;
      }
      final name = '精校校准文风（$usedSceneCount 章 · ${metrics.charCount} 字）';
      final excludeText = excludedAiCount > 0
          ? '，已自动排除 $excludedAiCount 章纯 AI 初稿'
          : '';
      final profile = StyleProfileRecord(
        id: 'style-calibrated-${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        source: 'calibrated',
        jsonData: metrics.toProfileJson(
          name: name,
          notes:
              '自动基于 $usedSceneCount 章作者正文/精修稿校准（平均句长 ${metrics.avgSentenceLength.toStringAsFixed(1)} 字、对白占比 ${(metrics.dialogueRatio * 100).round()}%$excludeText）。',
        ),
      );
      workspace.saveCustomStyleProfile(
        profile,
        workflowMessage: '已根据作者正文自动校准文风。',
      );
      setState(
        () => _statusMessage =
            '已基于 $usedSceneCount 章作者正文/精修稿（${metrics.charCount} 字）完成校准：${metrics.pov} · ${metrics.sentenceLengthLabel} · 对白${metrics.dialogueRatioLabel} · 节奏${metrics.pacingLabel}$excludeText。',
      );
    } finally {
      if (mounted) setState(() => _calibrating = false);
    }
  }

  Future<void> _openManualStyleDialog() async {
    final input = await showDialog<_ManualStyleInput>(
      context: context,
      barrierLabel: '关闭文风创建弹窗',
      builder: (_) => const _ManualStyleDialog(),
    );
    if (input == null || !mounted) return;
    final workspace = ref.read(appWorkspaceStoreProvider);
    final resolvedName = input.name.isEmpty ? '自定义文风' : input.name;
    workspace.saveCustomStyleProfile(
      StyleProfileRecord(
        id: 'style-manual-${DateTime.now().microsecondsSinceEpoch}',
        name: resolvedName,
        source: 'manual',
        jsonData: <String, Object?>{
          'schema_version': '1.0',
          'name': resolvedName,
          'pov': input.pov,
          'sentence_length': input.sentenceLength,
          'dialogue_ratio': input.dialogueRatio,
          'pacing': input.pacing,
          'notes': input.notes,
        },
      ),
    );
    setState(() => _statusMessage = '已创建并启用文风档案「$resolvedName」。');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final workspace = ref.watch(appWorkspaceStoreProvider);
    final store = workspace.styleFacade;
    final profiles = store.styleProfiles;
    final eligibleCount = workspace.scenes
        .where((s) => s.writingStatus.isStyleCalibrationEligible)
        .length;
    final aiDraftCount = workspace.scenes
        .where((s) => s.writingStatus == SceneWritingStatus.aiDraft)
        .length;
    final selectedProfile = store.selectedStyleProfile;
    final selectedProfileId =
        selectedProfile?.id ?? (profiles.isEmpty ? '' : profiles.first.id);
    final isEnabled = selectedProfile != null;
    final styleName = selectedProfile?.name ?? '文风参考';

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
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDesignTokens.space24,
          vertical: AppDesignTokens.space20,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: appPanelDecoration(context),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('文风设置', style: theme.textTheme.titleLarge),
                    const SizedBox(height: 6),
                    Text(
                      '系统会选用手写或精修过的正文参与校准，纯 AI 初稿和空大纲会自动排除。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.secondaryText,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '当前样本：$eligibleCount 章作者正文/精修稿（参与校准） · $aiDraftCount 章纯 AI 初稿（自动排除）',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.tertiaryText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isEnabled ? '$styleName · 已启用' : '文风参考未启用',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: palette.secondaryText,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        FilledButton.icon(
                          key: ReferenceMaterialsPage.calibrateButtonKey,
                          onPressed: _calibrating ? null : _calibrateFromProse,
                          icon: const Icon(
                            Icons.auto_fix_high_outlined,
                            size: 18,
                          ),
                          label: Text(_calibrating ? '正在分析正文…' : '从精校正文校准文风'),
                        ),
                        OutlinedButton.icon(
                          key: ReferenceMaterialsPage.createManualButtonKey,
                          onPressed: _calibrating
                              ? null
                              : _openManualStyleDialog,
                          icon: const Icon(Icons.add_outlined, size: 18),
                          label: const Text('手动创建文风档案'),
                        ),
                      ],
                    ),
                    if (_statusMessage != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: appPanelDecoration(
                          context,
                          color: palette.subtle,
                        ),
                        child: Text(
                          _statusMessage!,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (profiles.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: appPanelDecoration(
                          context,
                          color: palette.subtle,
                        ),
                        child: const AppEmptyState(
                          title: '暂无文风档案',
                          message: '可先精校正文再校准文风，或手动创建。',
                        ),
                      )
                    else
                      RadioGroup<String>(
                        groupValue: selectedProfileId,
                        onChanged: (value) {
                          if (value != null) {
                            store.selectStyleProfile(value);
                          }
                        },
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final profile in profiles) ...[
                              _StyleProfileRadioTile(profile: profile),
                              const SizedBox(height: 8),
                            ],
                          ],
                        ),
                      ),
                    if (selectedProfile != null) ...[
                      const SizedBox(height: 12),
                      _ActiveStyleDimensionsCard(profile: selectedProfile),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ManualStyleInput {
  const _ManualStyleInput({
    required this.name,
    required this.notes,
    required this.pov,
    required this.sentenceLength,
    required this.dialogueRatio,
    required this.pacing,
  });

  final String name;
  final String notes;
  final String pov;
  final String sentenceLength;
  final String dialogueRatio;
  final String pacing;
}

class _ManualStyleDialog extends StatefulWidget {
  const _ManualStyleDialog();

  @override
  State<_ManualStyleDialog> createState() => _ManualStyleDialogState();
}

class _ManualStyleDialogState extends State<_ManualStyleDialog> {
  final TextEditingController _nameController = TextEditingController(
    text: '自定义文风',
  );
  final TextEditingController _notesController = TextEditingController();
  String _pov = '第三人称限知';
  String _sentenceLength = '均衡';
  String _dialogueRatio = '中';
  String _pacing = '均衡';

  @override
  void dispose() {
    _nameController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DesktopModalDialog(
      title: '创建文风档案',
      width: 520,
      description: '设定叙事视角、句长、对白占比与节奏，供 AI 续写和改稿参考。',
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(labelText: '文风名称'),
          ),
          const SizedBox(height: 12),
          _buildChoiceRow(
            label: '叙事视角',
            options: const ['第一人称受限', '第三人称限知', '第三人称多视角'],
            selected: _pov,
            onSelect: (v) => setState(() => _pov = v),
          ),
          const SizedBox(height: 10),
          _buildChoiceRow(
            label: '句长偏好',
            options: const ['短句', '短中句', '均衡', '中长句'],
            selected: _sentenceLength,
            onSelect: (v) => setState(() => _sentenceLength = v),
          ),
          const SizedBox(height: 10),
          _buildChoiceRow(
            label: '对白占比',
            options: const ['低', '中', '高'],
            selected: _dialogueRatio,
            onSelect: (v) => setState(() => _dialogueRatio = v),
          ),
          const SizedBox(height: 10),
          _buildChoiceRow(
            label: '整体节奏',
            options: const ['紧凑', '均衡', '慢燃'],
            selected: _pacing,
            onSelect: (v) => setState(() => _pacing = v),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notesController,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: '备注（选填）',
              hintText: '例如：人物对话要有活人感，少用套话',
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
          onPressed: () => Navigator.of(context).pop(
            _ManualStyleInput(
              name: _nameController.text.trim(),
              notes: _notesController.text.trim(),
              pov: _pov,
              sentenceLength: _sentenceLength,
              dialogueRatio: _dialogueRatio,
              pacing: _pacing,
            ),
          ),
          child: const Text('保存并启用'),
        ),
      ],
    );
  }

  Widget _buildChoiceRow({
    required String label,
    required List<String> options,
    required String selected,
    required ValueChanged<String> onSelect,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final opt in options)
              ChoiceChip(
                label: Text(opt),
                selected: selected == opt,
                onSelected: (_) => onSelect(opt),
              ),
          ],
        ),
      ],
    );
  }
}

class _ActiveStyleDimensionsCard extends StatelessWidget {
  const _ActiveStyleDimensionsCard({required this.profile});

  final StyleProfileRecord profile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final data = profile.jsonData;
    final pov = data['pov']?.toString().trim() ?? '';
    final sentence = data['sentence_length']?.toString().trim() ?? '';
    final dialogue = data['dialogue_ratio']?.toString().trim() ?? '';
    final pacing = data['pacing']?.toString().trim() ?? '';
    final notes = data['notes']?.toString().trim() ?? '';

    final chips = <String>[
      if (pov.isNotEmpty) '视角：$pov',
      if (sentence.isNotEmpty) '句长：$sentence',
      if (dialogue.isNotEmpty) '对白：$dialogue',
      if (pacing.isNotEmpty) '节奏：$pacing',
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: appPanelDecoration(context, color: palette.subtle),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'AI 生成时会参考「${profile.name}」的文风特征',
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: AppDesignTokens.weightSemibold,
            ),
          ),
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final chip in chips)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: AppDesignTokens.borderRadiusSmall,
                      border: Border.all(color: palette.border),
                    ),
                    child: Text(chip, style: theme.textTheme.bodySmall),
                  ),
              ],
            ),
          ],
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              notes,
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.secondaryText,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StyleProfileRadioTile extends StatelessWidget {
  const _StyleProfileRadioTile({required this.profile});

  final StyleProfileRecord profile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final sourceLabel = switch (profile.source) {
      'book_creation' => '开书创建',
      'calibrated' => '精校正文校准',
      'manual' => '手动创建',
      'json' => '档案导入',
      'questionnaire' => '问卷生成',
      _ => profile.source,
    };
    return DecoratedBox(
      decoration: appPanelDecoration(context, color: palette.surface),
      child: RadioListTile<String>(
        value: profile.id,
        title: Text(profile.name, style: theme.textTheme.bodyMedium),
        subtitle: Text(sourceLabel, style: theme.textTheme.bodySmall),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/llm/acp/acp_process_manager.dart';
import '../../../app/state/app_settings_storage.dart';
import '../../../app/state/app_settings_store.dart';
import '../../../app/state/app_settings_store_validation.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/app_loading_state.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../account/domain/account_models.dart';
import '../../account/presentation/account_auth_sheet.dart';
import '../../story_generation/plugin/multi_agent_story_studio_plugin.dart';

class SettingsFieldInputBox extends StatelessWidget {
  const SettingsFieldInputBox({
    required this.label,
    required this.controller,
    this.fieldKey,
    this.obscureText = false,
    this.placeholder,
    this.suffix,
    this.onToggleObscure,
    this.keyboardType,
    this.inputFormatters,
    super.key,
  });

  final String label;
  final TextEditingController controller;
  final Key? fieldKey;
  final bool obscureText;
  final String? placeholder;
  final String? suffix;
  final VoidCallback? onToggleObscure;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: AppDesignTokens.space8),
        TextField(
          key: fieldKey,
          controller: controller,
          obscureText: obscureText,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          decoration: InputDecoration(
            hintText: placeholder,
            suffixText: suffix,
            suffixIcon: onToggleObscure != null
                ? IconButton(
                    icon: Icon(
                      obscureText ? Icons.visibility_off : Icons.visibility,
                      size: AppDesignTokens.iconMedium,
                    ),
                    onPressed: onToggleObscure,
                    tooltip: obscureText ? '显示密钥' : '隐藏密钥',
                  )
                : null,
          ),
        ),
      ],
    );
  }
}

class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    required this.title,
    this.subtitle,
    required this.children,
    super.key,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppDesignTokens.space16),
      decoration: BoxDecoration(
        color: palette.subtle,
        borderRadius: AppDesignTokens.borderRadiusLarge,
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          if (subtitle case final detail?) ...[
            const SizedBox(height: AppDesignTokens.space4),
            Text(
              detail,
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.foregroundPrimary,
              ),
            ),
          ],
          const SizedBox(height: AppDesignTokens.space12),
          ...children,
        ],
      ),
    );
  }
}

class SettingsAiConnectionSection extends ConsumerStatefulWidget {
  const SettingsAiConnectionSection({
    required this.store,
    required this.agent,
    required this.onSelectAgent,
    required this.acpPathController,
    required this.acpModelController,
    super.key,
  });

  final AppSettingsStore store;
  final AcpAgent agent;
  final ValueChanged<AcpAgent> onSelectAgent;
  final TextEditingController acpPathController;
  final TextEditingController acpModelController;

  @override
  ConsumerState<SettingsAiConnectionSection> createState() =>
      _SettingsAiConnectionSectionState();
}

class _SettingsAiConnectionSectionState
    extends ConsumerState<SettingsAiConnectionSection> {
  Future<AcpProbeResult>? _probe;

  void _probeConnection() {
    final manager = ref.read(acpProbeManagerProvider(widget.agent));
    setState(() {
      _probe = manager.probeConnection(
        customPath: widget.acpPathController.text,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final mode = widget.store.snapshot.aiConnectionMode;
    return SettingsGroup(
      title: 'AI 连接方式',
      children: [
        Wrap(
          spacing: AppDesignTokens.space8,
          runSpacing: AppDesignTokens.space8,
          children: [
            for (final (value, label) in const [
              (AiConnectionMode.byok, '自有密钥'),
              (AiConnectionMode.acp, '本地 AI 工具'),
              (AiConnectionMode.n0velAccountFree, 'n0vel 免费账号'),
            ])
              SettingsChoiceButton(
                label: label,
                selected: mode == value,
                onTap: () {
                  if (mode != value) {
                    _saveSettingsPreference(
                      context,
                      widget.store.setAiConnectionMode(value),
                      failureMessage: '无法切换 AI 连接方式。',
                    );
                  }
                },
              ),
          ],
        ),
        if (mode == AiConnectionMode.acp) ...[
          const SizedBox(height: AppDesignTokens.space16),
          if (supportsAcpConnection)
            _buildAcpSettings(context)
          else
            const Text('本地 AI 工具仅支持桌面系统。'),
        ],
        if (mode == AiConnectionMode.n0velAccountFree) ...[
          const SizedBox(height: AppDesignTokens.space16),
          _buildAccountSettings(context),
        ],
      ],
    );
  }

  Widget _buildAcpSettings(BuildContext context) {
    return FutureBuilder<AcpProbeResult>(
      future: _probe,
      builder: (context, probe) {
        final probing = probe.connectionState == ConnectionState.waiting;
        final result = probe.data;
        final palette = desktopPalette(context);
        final model = widget.acpModelController;
        final agent = widget.agent;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InputDecorator(
              decoration: const InputDecoration(labelText: 'AI 工具类型'),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<AcpAgent>(
                  value: agent,
                  isDense: true,
                  isExpanded: true,
                  items: [
                    for (final item in AcpAgent.values)
                      DropdownMenuItem(value: item, child: Text(item.label)),
                  ],
                  onChanged: (value) {
                    if (value != null && value != agent) {
                      widget.onSelectAgent(value);
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: AppDesignTokens.space12),
            SettingsFieldInputBox(
              label: '${agent.label} 程序路径',
              controller: widget.acpPathController,
              placeholder: '留空时自动查找 ${agent.executable}',
            ),
            const SizedBox(height: AppDesignTokens.space12),
            SettingsFieldInputBox(
              label: '${agent.label} 模型',
              controller: model,
              placeholder: '留空时使用 ${agent.label} 默认模型',
            ),
            if (!probing && result != null && result.models.isNotEmpty) ...[
              const SizedBox(height: AppDesignTokens.space8),
              PopupMenuButton<String>(
                tooltip: '选择已检测到的模型',
                initialValue: model.text.trim(),
                onSelected: (value) => model.text = value,
                itemBuilder: (context) => [
                  for (final value in result.models)
                    PopupMenuItem(value: value, child: Text(value)),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDesignTokens.space12,
                    vertical: AppDesignTokens.space8,
                  ),
                  decoration: BoxDecoration(
                    color: palette.buttonSecondaryFill,
                    border: Border.all(color: palette.buttonSecondaryBorder),
                    borderRadius: const BorderRadius.all(
                      Radius.circular(AppDesignTokens.radiusFull),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          result.models.contains(model.text.trim())
                              ? model.text.trim()
                              : '选择已检测到的模型',
                          style: Theme.of(context).textTheme.labelMedium,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: AppDesignTokens.space8),
                      Icon(
                        Icons.keyboard_arrow_down,
                        color: palette.secondaryText,
                        size: AppDesignTokens.iconMedium,
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppDesignTokens.space12),
            Wrap(
              spacing: AppDesignTokens.space8,
              runSpacing: AppDesignTokens.space8,
              children: [
                OutlinedButton(
                  onPressed: probing ? null : _probeConnection,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (probing) ...[
                        const AppLoadingIndicator(
                          variant: AppLoadingVariant.inline,
                          size: 14,
                          strokeWidth: 2,
                        ),
                        const SizedBox(width: AppDesignTokens.space8),
                      ],
                      Text(probing ? '正在检测…' : '检测连接与模型'),
                    ],
                  ),
                ),
                FilledButton(
                  onPressed: () => _saveSettingsPreference(
                    context,
                    widget.store.updateAcpSettings(
                      agent: agent,
                      executablePath: widget.acpPathController.text,
                      model: model.text,
                    ),
                    failureMessage: '无法保存本地工具设置。',
                  ),
                  child: const Text('保存本地工具设置'),
                ),
              ],
            ),
            if (!probing && (probe.hasError || result != null)) ...[
              const SizedBox(height: AppDesignTokens.space8),
              Semantics(
                liveRegion: true,
                child: Text(
                  probe.hasError
                      ? '${agent.label} 检测失败。${probe.error}'
                      : result!.detail ?? '${agent.label} 已连接。',
                  style: TextStyle(
                    color: probe.hasError || result?.authenticated != true
                        ? palette.danger
                        : palette.success,
                  ),
                ),
              ),
              if (result?.authenticated == false && agent == AcpAgent.agy)
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(
                      const ClipboardData(text: 'agy acp --login'),
                    );
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已复制登录命令：agy acp --login')),
                    );
                  },
                  icon: const Icon(Icons.copy, size: AppDesignTokens.iconSmall),
                  label: const Text('复制 agy acp --login'),
                ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildAccountSettings(BuildContext context) {
    final store = ref.watch(accountSessionStoreProvider);
    final palette = desktopPalette(context);
    return FutureBuilder<void>(
      future: store.ready,
      builder: (context, ready) {
        if (ready.connectionState != ConnectionState.done) {
          return const Text('正在读取账号状态…');
        }
        if (ready.hasError) {
          return Text('无法读取账号状态。', style: TextStyle(color: palette.danger));
        }
        final state = store.snapshot;
        final quota = state.quota;
        final exhausted = state.status == AccountAuthStatus.quotaExhausted;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(switch (state.status) {
              AccountAuthStatus.signedOut => '未登录',
              AccountAuthStatus.signingIn => '正在登录…',
              AccountAuthStatus.signedIn ||
              AccountAuthStatus.quotaExhausted => state.user!.email,
            }),
            if (exhausted)
              Text('免费 AI 额度已用完', style: TextStyle(color: palette.danger)),
            if (quota != null) ...[
              const SizedBox(height: AppDesignTokens.space8),
              Text('剩余次数 ${quota.remainingRequests} / ${quota.dailyLimit}'),
              const SizedBox(height: AppDesignTokens.space4),
              LinearProgressIndicator(
                value: quota.dailyLimit > 0
                    ? (quota.remainingRequests / quota.dailyLimit).clamp(0, 1)
                    : 0,
                semanticsLabel: '免费 AI 剩余次数',
                color: palette.accentPrimary,
                backgroundColor: palette.borderSubtle,
              ),
            ] else if (store.isSignedIn && !exhausted) ...[
              const SizedBox(height: AppDesignTokens.space4),
              const Text('额度暂不可用'),
            ],
            const SizedBox(height: AppDesignTokens.space12),
            OutlinedButton(
              onPressed: () =>
                  showAccountAuthDialog(context, sessionStore: store),
              child: Text(store.isSignedIn ? '管理账号与额度' : '登录或注册'),
            ),
          ],
        );
      },
    );
  }
}

class SettingsWorkbenchPreferences extends StatelessWidget {
  const SettingsWorkbenchPreferences({required this.store, super.key});

  final AppSettingsStore store;

  @override
  Widget build(BuildContext context) {
    final snapshot = store.snapshot;
    return SettingsGroup(
      title: '写作画布排版',
      subtitle: '调整正文显示和打开工作台时的专注程度。',
      children: [
        _SettingsPreferenceSlider(
          label: '字号',
          value: snapshot.editorFontSize,
          range: AppSettingsSnapshot.fontSizeRange,
          divisions: 14,
          unit: ' px',
          onChanged: (value) => store.updateEditorTypography(fontSize: value),
        ),
        _SettingsPreferenceSlider(
          label: '行高',
          value: snapshot.editorLineHeight,
          range: AppSettingsSnapshot.lineHeightRange,
          divisions: 20,
          unit: '×',
          onChanged: (value) => store.updateEditorTypography(lineHeight: value),
        ),
        _SettingsPreferenceSlider(
          label: '正文宽度',
          value: snapshot.editorMaxWidth,
          range: AppSettingsSnapshot.maxWidthRange,
          divisions: 20,
          unit: ' px',
          onChanged: (value) => store.updateEditorTypography(maxWidth: value),
        ),
        Text('默认专注档位', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: AppDesignTokens.space8),
        Wrap(
          spacing: AppDesignTokens.space8,
          runSpacing: AppDesignTokens.space8,
          children: [
            for (final (tier, label) in const [
              ('standard', '标准专注'),
              ('deep', '极致专注'),
            ])
              SettingsChoiceButton(
                label: label,
                selected: snapshot.defaultFocusTier == tier,
                onTap: () => _saveSettingsPreference(
                  context,
                  store.setDefaultFocusTier(tier),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppDesignTokens.space8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('章节完成自动 AI 评分'),
          value: snapshot.autoChapterRatingEnabled,
          onChanged: (enabled) => _saveSettingsPreference(
            context,
            store.setAutoChapterRatingEnabled(enabled),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            defaultTargetPlatform == TargetPlatform.macOS
                ? '按住 Option (⌥) 悬停显示实体资料卡'
                : '按住 Alt 悬停显示实体资料卡',
          ),
          value: snapshot.hoverCardRequiresAlt,
          onChanged: (enabled) => _saveSettingsPreference(
            context,
            store.setHoverCardRequiresAlt(enabled),
          ),
        ),
      ],
    );
  }
}

class _SettingsPreferenceSlider extends StatefulWidget {
  const _SettingsPreferenceSlider({
    required this.label,
    required this.value,
    required this.range,
    required this.divisions,
    required this.unit,
    required this.onChanged,
  });

  final String label;
  final double value;
  final ({double min, double max, double initial}) range;
  final int divisions;
  final String unit;
  final Future<AppSettingsSaveResult> Function(double value) onChanged;

  @override
  State<_SettingsPreferenceSlider> createState() =>
      _SettingsPreferenceSliderState();
}

class _SettingsPreferenceSliderState extends State<_SettingsPreferenceSlider> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final value = _dragValue ?? widget.value;
    String formatValue(double value) =>
        '${value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}${widget.unit}';
    final label = formatValue(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${widget.label} $label',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        Slider(
          value: value,
          min: widget.range.min,
          max: widget.range.max,
          divisions: widget.divisions,
          label: label,
          semanticFormatterCallback: (value) =>
              '${widget.label} ${formatValue(value)}',
          onChanged: (value) => setState(() => _dragValue = value),
          onChangeEnd: (value) async {
            setState(() => _dragValue = null);
            await _saveSettingsPreference(context, widget.onChanged(value));
          },
        ),
      ],
    );
  }
}

Future<void> _saveSettingsPreference(
  BuildContext context,
  Future<AppSettingsSaveResult> pendingSave, {
  String failureMessage = '无法保存写作画布偏好。',
}) async {
  final result = await pendingSave;
  if (!result.succeededWithoutWarnings && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$failureMessage${result.detail ?? ''}')),
    );
  }
}

class SettingsPluginManagement extends StatelessWidget {
  const SettingsPluginManagement({required this.settings, super.key});

  final AppSettingsStore settings;
  static const _pluginId = MultiAgentStoryStudioPlugin.pluginId;

  @override
  Widget build(BuildContext context) => SettingsGroup(
    title: '插件管理',
    children: [
      SwitchListTile(
        key: const ValueKey('settings-plugin-$_pluginId'),
        contentPadding: EdgeInsets.zero,
        title: const Text('多角色扮演与试写工作室'),
        subtitle: const Text('模拟角色对话，生成场景试写稿并审阅候选稿。'),
        value: MultiAgentStoryStudioPlugin.isEnabled(settings),
        onChanged: (enabled) async {
          try {
            final result = await settings.setPluginEnabled(_pluginId, enabled);
            if (!result.succeededWithoutWarnings && context.mounted) {
              final detail = result.detail?.trim();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    detail == null || detail.isEmpty
                        ? '无法保存插件设置。'
                        : '无法保存插件设置。$detail',
                  ),
                ),
              );
            }
          } catch (error) {
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text('无法保存插件设置。$error')));
            }
          }
        },
      ),
    ],
  );
}

class SettingsChoiceButton extends StatelessWidget {
  const SettingsChoiceButton({
    this.buttonKey,
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final Key? buttonKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        key: buttonKey,
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.foregroundPrimary,
          backgroundColor: selected
              ? Color.alphaBlend(
                  palette.primary.withValues(alpha: 0.14),
                  palette.buttonSecondaryFill,
                )
              : palette.buttonSecondaryFill,
          side: BorderSide(
            color: selected ? palette.primary : palette.buttonSecondaryBorder,
            width: selected ? 1.5 : 1,
          ),
          textStyle: theme.textTheme.labelMedium?.copyWith(
            fontWeight: selected
                ? AppDesignTokens.weightSemibold
                : AppDesignTokens.weightMedium,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              Icon(
                Icons.check,
                size: AppDesignTokens.iconSmall,
                color: palette.primary,
              ),
              const SizedBox(width: AppDesignTokens.space4),
            ],
            Text(label),
          ],
        ),
      ),
    );
  }
}

class SettingsProviderCatalogCard extends StatelessWidget {
  const SettingsProviderCatalogCard({
    required this.entry,
    required this.onAdd,
    required this.onSetPrimary,
    super.key,
  });

  final AppLlmProviderCatalogEntry entry;
  final Future<void> Function() onAdd;
  final Future<void> Function() onSetPrimary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppDesignTokens.space12),
      decoration: BoxDecoration(
        color: palette.elevated,
        borderRadius: AppDesignTokens.borderRadiusMedium,
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${entry.providerName} · ${entry.model}',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              Text(
                entry.requiresApiKey ? '需密钥' : '本地无需密钥',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: AppDesignTokens.space4),
          Text(entry.summary, style: theme.textTheme.bodySmall),
          const SizedBox(height: AppDesignTokens.space4),
          Text(
            entry.baseUrl,
            style: theme.textTheme.bodySmall,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: AppDesignTokens.space12),
          Wrap(
            spacing: AppDesignTokens.space8,
            runSpacing: AppDesignTokens.space8,
            children: [
              OutlinedButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add, size: AppDesignTokens.iconMedium),
                label: const Text('添加'),
              ),
              OutlinedButton.icon(
                onPressed: onSetPrimary,
                icon: const Icon(
                  Icons.radio_button_checked,
                  size: AppDesignTokens.iconMedium,
                ),
                label: const Text('设为默认'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class SettingsProfileCard extends StatelessWidget {
  const SettingsProfileCard({
    required this.profile,
    required this.onEdit,
    required this.onDelete,
    this.onTest,
    this.onSetPrimary,
    this.isPrimary = false,
    this.isTesting = false,
    super.key,
  });

  final AppLlmProviderProfile profile;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onTest;
  final VoidCallback? onSetPrimary;
  final bool isPrimary;
  final bool isTesting;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppDesignTokens.space12),
      decoration: BoxDecoration(
        color: palette.elevated,
        borderRadius: AppDesignTokens.borderRadiusLarge,
        border: Border.all(
          color: isPrimary ? palette.primary : palette.border,
          width: isPrimary ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppDesignTokens.space8,
                  runSpacing: AppDesignTokens.space4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${profile.providerName} · ${profile.model}',
                      style: theme.textTheme.bodyMedium,
                    ),
                    if (isPrimary)
                      Semantics(
                        container: true,
                        label: '默认模型',
                        excludeSemantics: true,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppDesignTokens.space8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Color.alphaBlend(
                              palette.primary.withValues(alpha: 0.14),
                              palette.elevated,
                            ),
                            borderRadius: BorderRadius.circular(
                              AppDesignTokens.radiusFull,
                            ),
                            border: Border.all(color: palette.primary),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.radio_button_checked,
                                size: 14,
                                color: palette.primary,
                              ),
                              const SizedBox(width: AppDesignTokens.space4),
                              Text(
                                '默认',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: palette.primary,
                                  fontWeight: AppDesignTokens.weightSemibold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppDesignTokens.space4),
                Text(
                  profile.baseUrl,
                  style: theme.textTheme.bodySmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (onTest != null)
            IconButton(
              icon: isTesting
                  ? const AppLoadingIndicator(
                      variant: AppLoadingVariant.inline,
                      size: 16,
                      strokeWidth: 2,
                    )
                  : const Icon(
                      Icons.wifi_tethering,
                      size: AppDesignTokens.iconMedium,
                    ),
              onPressed: isTesting ? null : onTest,
              tooltip: isTesting ? '正在测试连接' : '测试连接',
            ),
          if (!isPrimary && onSetPrimary != null)
            IconButton(
              icon: const Icon(
                Icons.radio_button_unchecked,
                size: AppDesignTokens.iconMedium,
              ),
              onPressed: onSetPrimary,
              tooltip: '设为默认',
            ),
          if (onEdit != null)
            IconButton(
              icon: const Icon(
                Icons.edit_outlined,
                size: AppDesignTokens.iconMedium,
              ),
              onPressed: onEdit,
              tooltip: '编辑',
            ),
          if (onDelete != null)
            IconButton(
              icon: const Icon(
                Icons.delete_outline,
                size: AppDesignTokens.iconMedium,
              ),
              onPressed: onDelete,
              tooltip: '删除',
            ),
        ],
      ),
    );
  }
}

class SettingsRouteCard extends StatelessWidget {
  const SettingsRouteCard({
    required this.route,
    required this.profiles,
    required this.onEdit,
    required this.onDelete,
    super.key,
  });

  final AppLlmRequestProviderRoute route;
  final List<AppLlmProviderProfile> profiles;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final profileName =
        profiles
            .where((p) => p.id == route.providerProfileId)
            .map((p) => '${p.providerName} (${p.model})')
            .firstOrNull ??
        route.providerProfileId;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppDesignTokens.space12),
      decoration: BoxDecoration(
        color: palette.elevated,
        borderRadius: AppDesignTokens.borderRadiusLarge,
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tracePatternLabel(route.traceNamePattern),
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: AppDesignTokens.space4),
                Text(
                  profileName,
                  style: theme.textTheme.bodySmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(
              Icons.edit_outlined,
              size: AppDesignTokens.iconMedium,
            ),
            onPressed: onEdit,
            tooltip: '编辑',
          ),
          IconButton(
            icon: const Icon(
              Icons.delete_outline,
              size: AppDesignTokens.iconMedium,
            ),
            onPressed: onDelete,
            tooltip: '删除',
          ),
        ],
      ),
    );
  }
}

const kRoutePatternOptions = <(String, String)>[
  ('scene_prose_generation', '正文写作'),
  ('scene_director_polish', '导演润色'),
  ('scene_roleplay_turn', '角色扮演回合'),
  ('scene_roleplay_arbitrate', '角色仲裁'),
  ('scene_editorial', '编辑'),
  ('scene_beat_resolve', '节拍解析'),
  ('dynamic_role', '动态角色'),
  ('language_polish', '语言润色'),
  ('scene_quality_scoring', '质量评分'),
  ('scene_combined_review', '综合审查'),
  ('scene_review_*', '审查（全部）'),
];

String tracePatternLabel(String pattern) {
  for (final (value, label) in kRoutePatternOptions) {
    if (pattern == value ||
        (!value.endsWith('*') && pattern.startsWith(value))) {
      return label;
    }
  }
  return '自定义请求';
}

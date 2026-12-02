import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/plugins/workbench_plugin_host.dart';
import '../../../app/state/app_settings_storage.dart';
import '../../../app/state/app_settings_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';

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
                onTap: () => _saveWorkbenchPreference(
                  context,
                  store.setDefaultFocusTier(tier),
                ),
              ),
          ],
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
            await _saveWorkbenchPreference(context, widget.onChanged(value));
          },
        ),
      ],
    );
  }
}

Future<void> _saveWorkbenchPreference(
  BuildContext context,
  Future<AppSettingsSaveResult> pendingSave,
) async {
  final result = await pendingSave;
  if (!result.succeededWithoutWarnings && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('无法保存写作画布偏好。${result.detail ?? ''}')),
    );
  }
}

class SettingsPluginManagement extends StatelessWidget {
  const SettingsPluginManagement({required this.host, super.key});

  final WorkbenchPluginHost host;

  @override
  Widget build(BuildContext context) => SettingsGroup(
    title: '插件管理',
    children: [
      for (final plugin in host.plugins)
        SwitchListTile(
          key: ValueKey('settings-plugin-${plugin.id}'),
          contentPadding: EdgeInsets.zero,
          title: Text(plugin.displayName),
          subtitle: Text(plugin.description),
          value: host.isEnabled(plugin.id),
          onChanged: (enabled) async {
            try {
              await host.setPluginEnabled(plugin.id, enabled);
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
    if (selected) {
      return FilledButton(key: buttonKey, onPressed: onTap, child: Text(label));
    }
    return OutlinedButton(key: buttonKey, onPressed: onTap, child: Text(label));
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
              FilledButton.icon(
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
    super.key,
  });

  final AppLlmProviderProfile profile;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onTest;
  final VoidCallback? onSetPrimary;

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
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${profile.providerName} · ${profile.model}',
                  style: theme.textTheme.bodyMedium,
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
              icon: const Icon(
                Icons.wifi_tethering,
                size: AppDesignTokens.iconMedium,
              ),
              onPressed: onTest,
              tooltip: '测试连接',
            ),
          if (onSetPrimary != null)
            IconButton(
              icon: const Icon(
                Icons.radio_button_checked,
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
                Tooltip(
                  message: route.traceNamePattern,
                  child: Text(
                    tracePatternLabel(route.traceNamePattern),
                    style: theme.textTheme.bodyMedium,
                  ),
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
  ('scene_prose_generation', '散文生成'),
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

import 'package:flutter/material.dart';

import '../../../app/state/app_settings_store.dart';
import '../../../app/widgets/desktop_shell.dart';
import 'settings_shell_components.dart';

Future<void> showProviderCatalogDialog({
  required BuildContext context,
  required AppSettingsStore store,
  required void Function(AppSettingsSnapshot) onSynchronizeControllers,
}) async {
  await showDialog<void>(
    context: context,
    barrierLabel: '关闭',
    builder: (dialogContext) {
      return DesktopModalDialog(
        title: '一键添加供应商',
        width: 680,
        body: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 560),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in appLlmProviderCatalogEntries) ...[
                  SettingsProviderCatalogCard(
                    entry: entry,
                    onAdd: () async {
                      await store.addProviderFromCatalog(entry.id);
                      if (dialogContext.mounted) {
                        Navigator.of(dialogContext).pop();
                      }
                    },
                    onSetPrimary: () async {
                      await store.addProviderFromCatalog(
                        entry.id,
                        setAsPrimary: true,
                      );
                      if (!context.mounted) return;
                      onSynchronizeControllers(store.snapshot);
                      if (dialogContext.mounted) {
                        Navigator.of(dialogContext).pop();
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
        ],
      );
    },
  );
}

Future<void> showProfileDialog({
  required BuildContext context,
  required AppSettingsStore store,
  AppLlmProviderProfile? existing,
}) async {
  final profile = await showDialog<AppLlmProviderProfile>(
    context: context,
    barrierLabel: '关闭',
    builder: (_) => _ProfileDialog(existing: existing),
  );
  if (profile == null || !context.mounted) return;
  await store.upsertProviderProfile(profile);
}

class _ProfileDialog extends StatefulWidget {
  const _ProfileDialog({required this.existing});

  final AppLlmProviderProfile? existing;

  @override
  State<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<_ProfileDialog> {
  late final TextEditingController _idController = TextEditingController(
    text: widget.existing?.id,
  );
  late final TextEditingController _nameController = TextEditingController(
    text: widget.existing?.providerName,
  );
  late final TextEditingController _urlController = TextEditingController(
    text: widget.existing?.baseUrl,
  );
  late final TextEditingController _modelController = TextEditingController(
    text: widget.existing?.model,
  );
  late final TextEditingController _keyController = TextEditingController(
    text: widget.existing?.apiKey,
  );
  bool _keyVisible = false;

  @override
  void dispose() {
    _idController.dispose();
    _nameController.dispose();
    _urlController.dispose();
    _modelController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  void _submit() {
    final id = _idController.text.trim();
    final name = _nameController.text.trim();
    final url = _urlController.text.trim();
    final model = _modelController.text.trim();
    if (id.isEmpty || name.isEmpty || url.isEmpty || model.isEmpty) {
      return;
    }
    Navigator.of(context).pop(
      AppLlmProviderProfile(
        id: id,
        providerName: name,
        baseUrl: url,
        model: model,
        apiKey: _keyController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return DesktopModalDialog(
      title: existing == null ? '添加模型服务' : '编辑模型服务',
      width: 560,
      body: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _idController,
              readOnly: existing != null,
              decoration: const InputDecoration(
                labelText: '配置标识（英文，唯一，用于区分配置）',
                hintText: '例如：glm-review',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: '模型服务名称',
                hintText: '例如：智谱 GLM',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _urlController,
              decoration: const InputDecoration(
                labelText: '接口地址',
                hintText: 'https://open.bigmodel.cn/api/paas/v4',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _modelController,
              decoration: const InputDecoration(
                labelText: '模型',
                hintText: '例如：glm-5.1',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _keyController,
              obscureText: !_keyVisible,
              decoration: InputDecoration(
                labelText: '密钥',
                hintText: '输入密钥',
                suffixIcon: IconButton(
                  icon: Icon(
                    _keyVisible ? Icons.visibility : Icons.visibility_off,
                    size: 20,
                  ),
                  onPressed: () => setState(() => _keyVisible = !_keyVisible),
                  tooltip: _keyVisible ? '隐藏密钥' : '显示密钥',
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}

Future<void> showRouteDialog({
  required BuildContext context,
  required AppSettingsStore settingsStore,
  AppLlmRequestProviderRoute? existing,
}) async {
  final profiles = settingsStore.snapshot.providerProfiles;
  if (profiles.isEmpty) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      const SnackBar(content: Text('请先添加至少一个模型服务，再按场景分配模型')),
    );
    return;
  }
  final presetPatterns = kRoutePatternOptions.map((e) => e.$1).toSet();
  String selectedPattern =
      existing != null && presetPatterns.contains(existing.traceNamePattern)
      ? existing.traceNamePattern
      : kRoutePatternOptions.first.$1;
  String? selectedProfileId = existing?.providerProfileId ?? profiles.first.id;
  final result = await showDialog<bool>(
    context: context,
    barrierLabel: '关闭',
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          return DesktopModalDialog(
            title: existing != null ? '编辑分配' : '添加分配',
            width: 520,
            body: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: '写作场景'),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: selectedPattern,
                          isDense: true,
                          isExpanded: true,
                          items: kRoutePatternOptions
                              .map(
                                (opt) => DropdownMenuItem(
                                  value: opt.$1,
                                  child: Text(opt.$2),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setDialogState(() {
                                selectedPattern = v;
                              });
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '目标模型服务',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final profile in profiles)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: () {
                            setDialogState(() {
                              selectedProfileId = profile.id;
                            });
                          },
                          child: Row(
                            children: [
                              Icon(
                                selectedProfileId == profile.id
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_unchecked,
                                size: 18,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '${profile.providerName} · ${profile.model}',
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.left,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  if (selectedProfileId == null) {
                    return;
                  }
                  Navigator.of(dialogContext).pop(true);
                },
                child: const Text('保存'),
              ),
            ],
          );
        },
      );
    },
  );
  if (result != true) return;
  if (selectedProfileId == null) return;
  if (!context.mounted) return;
  await settingsStore.upsertRequestProviderRoute(
    AppLlmRequestProviderRoute(
      traceNamePattern: selectedPattern,
      providerProfileId: selectedProfileId!,
    ),
  );
}

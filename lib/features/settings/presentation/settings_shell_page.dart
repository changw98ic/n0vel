import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/llm/app_llm_client.dart';
import '../../../app/plugins/workbench_plugin_host.dart';
import '../../../app/state/app_settings_storage.dart';
import '../../../app/state/app_settings_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/app_loading_state.dart';
import '../../../app/widgets/desktop_shell.dart';
import 'settings_dialogs.dart';
import 'settings_shell_components.dart';

class SettingsShellPage extends ConsumerStatefulWidget {
  const SettingsShellPage({super.key});

  static const providerConfigKey = ValueKey<String>('settings-provider-config');
  static const baseUrlFieldKey = ValueKey<String>('settings-base-url-field');
  static const modelFieldKey = ValueKey<String>('settings-model-field');
  static const apiKeyFieldKey = ValueKey<String>('settings-api-key-field');
  static const connectTimeoutFieldKey = ValueKey<String>(
    'settings-connect-timeout-field',
  );
  static const sendTimeoutFieldKey = ValueKey<String>(
    'settings-send-timeout-field',
  );
  static const receiveTimeoutFieldKey = ValueKey<String>(
    'settings-receive-timeout-field',
  );
  static const maxConcurrentRequestsFieldKey = ValueKey<String>(
    'settings-max-concurrent-requests-field',
  );
  static const saveButtonKey = ValueKey<String>('settings-save-button');
  static const retrySecureStoreButtonKey = ValueKey<String>(
    'settings-retry-secure-store-button',
  );
  static const copyDiagnosticButtonKey = ValueKey<String>(
    'settings-copy-diagnostic-button',
  );
  static const themeLightButtonKey = ValueKey<String>('settings-theme-light');
  static const themeDarkButtonKey = ValueKey<String>('settings-theme-dark');
  static const addProfileButtonKey = ValueKey<String>(
    'settings-add-profile-button',
  );
  static const providerCatalogButtonKey = ValueKey<String>(
    'settings-provider-catalog-button',
  );
  static const addRouteButtonKey = ValueKey<String>(
    'settings-add-route-button',
  );

  @override
  ConsumerState<SettingsShellPage> createState() => _SettingsShellPageState();
}

class _QuickProviderPreset {
  const _QuickProviderPreset({
    required this.label,
    required this.providerName,
    required this.baseUrl,
    required this.model,
  });

  final String label;
  final String providerName;
  final String baseUrl;
  final String model;
}

const _quickProviderPresets = <_QuickProviderPreset>[
  _QuickProviderPreset(
    label: 'DeepSeek',
    providerName: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com/v1',
    model: 'deepseek-chat',
  ),
  _QuickProviderPreset(
    label: 'OpenAI',
    providerName: 'OpenAI',
    baseUrl: 'https://api.openai.com/v1',
    model: 'gpt-4.1-mini',
  ),
  _QuickProviderPreset(
    label: 'Moonshot (Kimi)',
    providerName: 'Moonshot',
    baseUrl: 'https://api.moonshot.cn/v1',
    model: 'moonshot-v1-8k',
  ),
  _QuickProviderPreset(
    label: '硅基流动',
    providerName: 'SiliconFlow',
    baseUrl: 'https://api.siliconflow.cn/v1',
    model: 'deepseek-ai/DeepSeek-V3',
  ),
  _QuickProviderPreset(
    label: 'Ollama 本地',
    providerName: 'Ollama',
    baseUrl: 'http://127.0.0.1:11434/v1',
    model: 'qwen2.5:14b',
  ),
];

class _SettingsShellPageState extends ConsumerState<SettingsShellPage> {
  static const _maxContentWidth = 1200.0;
  static const _header = DesktopHeaderBar(
    title: '设置',
    subtitle: '连接模型、调整界面与排版，更改即时生效或一键保存',
    showBackButton: true,
  );

  final _providerController = TextEditingController();
  final _baseUrlController = TextEditingController();
  final _modelController = TextEditingController();
  final _apiKeyController = TextEditingController();
  final _connectTimeoutController = TextEditingController();
  final _sendTimeoutController = TextEditingController();
  final _receiveTimeoutController = TextEditingController();
  final _maxConcurrentRequestsController = TextEditingController();
  final _acpPathController = TextEditingController();
  final _acpModelController = TextEditingController();
  AcpAgent? _draftAcpAgent;
  bool _hydratedFromStore = false;
  bool _apiKeyVisible = false;
  bool _showAdvancedNetwork = false;

  Iterable<TextEditingController> get _controllers => [
    _providerController,
    _baseUrlController,
    _modelController,
    _apiKeyController,
    _connectTimeoutController,
    _sendTimeoutController,
    _receiveTimeoutController,
    _maxConcurrentRequestsController,
    _acpPathController,
    _acpModelController,
  ];

  void _handleFormChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settingsStore = ref.watch(appSettingsStoreProvider);
    if (!settingsStore.isReady) {
      return const DesktopShellFrame(
        header: _header,
        body: Center(child: AppLoadingIndicator()),
      );
    }
    final settings = settingsStore.snapshot;
    if (!_hydratedFromStore) {
      _synchronizeControllers(settings);
      _acpPathController.text = settings.acpExecutablePath;
      _acpModelController.text = settings.acpModel;
      for (final controller in _controllers) {
        controller.addListener(_handleFormChanged);
      }
      _hydratedFromStore = true;
    }
    final pluginHost = ref.watch(workbenchPluginHostProvider);
    final feedback = settingsStore.feedback;
    final connectionTestState = settingsStore.connectionTestState;
    final diagnosticReport = settingsStore.diagnosticReport;
    final feedbackColor = _feedbackColor(feedback.tone);
    final parsedConnectTimeout =
        int.tryParse(_connectTimeoutController.text.trim()) ?? 0;
    final parsedSendTimeout =
        int.tryParse(_sendTimeoutController.text.trim()) ?? 0;
    final parsedReceiveTimeout =
        int.tryParse(_receiveTimeoutController.text.trim()) ?? 0;
    final hasSupportedModel = settingsStore.isSupportedModel(
      _modelController.text.trim(),
    );
    final canSaveConfigurationUi =
        _modelController.text.trim().isEmpty || hasSupportedModel;
    final showConnectionTestStatus =
        settings.aiConnectionMode == AiConnectionMode.byok &&
        !settingsStore.hasPersistenceIssue &&
        connectionTestState.status != AppSettingsConnectionTestStatus.idle;
    final statusTitle = showConnectionTestStatus
        ? connectionTestState.title
        : feedback.title;
    final statusMessage = showConnectionTestStatus
        ? connectionTestState.message
        : feedback.message;

    final providerPanel = _buildProviderPanel(
      context: context,
      theme: theme,
      settingsStore: settingsStore,
      pluginHost: pluginHost,
      settings: settings,
      feedbackColor: feedbackColor,
      parsedConnectTimeout: parsedConnectTimeout,
      parsedSendTimeout: parsedSendTimeout,
      parsedReceiveTimeout: parsedReceiveTimeout,
      canSaveConfigurationUi: canSaveConfigurationUi,
      statusTitle: statusTitle,
      statusMessage: statusMessage,
      diagnosticReport: diagnosticReport,
    );

    return PopScope(
      canPop: !_isFormDirty(settings),
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final shouldLeave = await showDialog<bool>(
          context: context,
          barrierLabel: '关闭',
          builder: (dialogContext) => DesktopModalDialog(
            title: '未保存的修改',
            description: '当前设置有未保存的修改，确定要离开吗？',
            body: null,
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('继续编辑'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('离开'),
              ),
            ],
          ),
        );
        if (shouldLeave == true && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: DesktopShellFrame(
        header: _header,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final horizontal = constraints.maxWidth < 720 ? 16.0 : 28.0;
            return ListView(
              padding: EdgeInsets.fromLTRB(horizontal, 20, horizontal, 48),
              children: [
                Align(
                  alignment: Alignment.topLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: _maxContentWidth,
                    ),
                    child: providerPanel,
                  ),
                ),
              ],
            );
          },
        ),
        statusBar: DesktopStatusStrip(
          leftText: statusTitle ?? '配置保存在本地 · 导出包不包含接口密钥',
          rightText: settings.themePreference == AppThemePreference.dark
              ? '深色模式'
              : '浅色模式',
        ),
      ),
    );
  }

  void _applyQuickPreset(_QuickProviderPreset preset) {
    setState(() {
      _providerController.text = preset.providerName;
      _baseUrlController.text = preset.baseUrl;
      _modelController.text = preset.model;
    });
  }

  Widget _buildProviderPanel({
    required BuildContext context,
    required ThemeData theme,
    required AppSettingsStore settingsStore,
    required WorkbenchPluginHost pluginHost,
    required AppSettingsSnapshot settings,
    required Color feedbackColor,
    required int parsedConnectTimeout,
    required int parsedSendTimeout,
    required int parsedReceiveTimeout,
    required bool canSaveConfigurationUi,
    required String? statusTitle,
    required String? statusMessage,
    required String? diagnosticReport,
  }) {
    final palette = desktopPalette(context);
    final showByok = settings.aiConnectionMode == AiConnectionMode.byok;

    final leftColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsAiConnectionSection(
          key: ValueKey(_draftAcpAgent ?? settings.acpAgent),
          store: settingsStore,
          agent: _draftAcpAgent ?? settings.acpAgent,
          onSelectAgent: (agent) {
            setState(() {
              _draftAcpAgent = agent;
              _acpPathController.text = agent == settings.acpAgent
                  ? settings.acpExecutablePath
                  : '';
              _acpModelController.text = agent == settings.acpAgent
                  ? settings.acpModel
                  : '';
            });
          },
          acpPathController: _acpPathController,
          acpModelController: _acpModelController,
        ),
        if (showByok) ...[
          const SizedBox(height: AppDesignTokens.space12),
          SettingsGroup(
            title: '默认模型',
            subtitle: '点选常用服务可自动填好地址与模型，只需粘贴密钥并保存。',
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in _quickProviderPresets)
                    SettingsChoiceButton(
                      label: preset.label,
                      selected:
                          _baseUrlController.text.trim() == preset.baseUrl,
                      onTap: () => _applyQuickPreset(preset),
                    ),
                ],
              ),
              const SizedBox(height: AppDesignTokens.space12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SettingsFieldInputBox(
                      label: '模型服务',
                      controller: _providerController,
                    ),
                  ),
                  const SizedBox(width: AppDesignTokens.space12),
                  Expanded(
                    child: SettingsFieldInputBox(
                      label: '模型',
                      controller: _modelController,
                      fieldKey: SettingsShellPage.modelFieldKey,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppDesignTokens.space12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SettingsFieldInputBox(
                      label: '接口地址',
                      controller: _baseUrlController,
                      fieldKey: SettingsShellPage.baseUrlFieldKey,
                    ),
                  ),
                  const SizedBox(width: AppDesignTokens.space12),
                  Expanded(
                    child: SettingsFieldInputBox(
                      label: '密钥',
                      controller: _apiKeyController,
                      fieldKey: SettingsShellPage.apiKeyFieldKey,
                      obscureText: !_apiKeyVisible,
                      placeholder: '输入密钥（本地 Ollama 可留空）',
                      onToggleObscure: () {
                        setState(() {
                          _apiKeyVisible = !_apiKeyVisible;
                        });
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppDesignTokens.space16),
              _buildConnectionActions(
                showSave: true,
                feedbackColor: feedbackColor,
                canSaveConfigurationUi: canSaveConfigurationUi,
                parsedConnectTimeout: parsedConnectTimeout,
                parsedSendTimeout: parsedSendTimeout,
                parsedReceiveTimeout: parsedReceiveTimeout,
                statusTitle: statusTitle,
                diagnosticReport: diagnosticReport,
              ),
              if (diagnosticReport == null &&
                  statusMessage != null &&
                  statusMessage.isNotEmpty) ...[
                const SizedBox(height: AppDesignTokens.space8),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    statusMessage,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: statusTitle == null ? null : feedbackColor,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppDesignTokens.space12),
          SettingsGroup(
            title: '多模型服务配置',
            subtitle: '可选：为不同创作阶段指定独立模型服务；未配置时统一使用默认模型。',
            children: [
              if (settings.providerProfiles.isEmpty)
                Text('暂无额外模型服务。', style: theme.textTheme.bodySmall)
              else ...[
                for (final profile in settings.providerProfiles) ...[
                  SettingsProfileCard(
                    profile: profile,
                    onTest: () => _testProfileConnection(profile),
                    onSetPrimary: profile.id == 'primary'
                        ? null
                        : () {
                            ref
                                .read(appSettingsStoreProvider)
                                .setPrimaryProviderProfile(profile.id);
                            _synchronizeControllers(
                              ref.read(appSettingsStoreProvider).snapshot,
                            );
                          },
                    onEdit: profile.id == 'primary'
                        ? null
                        : () => showProfileDialog(
                            context: context,
                            store: ref.read(appSettingsStoreProvider),
                            existing: profile,
                          ),
                    onDelete: profile.id == 'primary'
                        ? null
                        : () {
                            ref
                                .read(appSettingsStoreProvider)
                                .removeProviderProfile(profile.id);
                          },
                  ),
                  const SizedBox(height: AppDesignTokens.space8),
                ],
              ],
              Wrap(
                spacing: AppDesignTokens.space8,
                runSpacing: AppDesignTokens.space8,
                children: [
                  FilledButton.icon(
                    key: SettingsShellPage.providerCatalogButtonKey,
                    onPressed: () => showProviderCatalogDialog(
                      context: context,
                      store: settingsStore,
                      onSynchronizeControllers: _synchronizeControllers,
                    ),
                    icon: const Icon(
                      Icons.add_circle_outline,
                      size: AppDesignTokens.iconMedium,
                    ),
                    label: const Text('一键添加供应商'),
                  ),
                  OutlinedButton.icon(
                    key: SettingsShellPage.addProfileButtonKey,
                    onPressed: () => showProfileDialog(
                      context: context,
                      store: ref.read(appSettingsStoreProvider),
                    ),
                    icon: const Icon(
                      Icons.edit_note,
                      size: AppDesignTokens.iconMedium,
                    ),
                    label: const Text('手动配置'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      ref
                          .read(appSettingsStoreProvider)
                          .applySingleChapterGenerationProviderPreset();
                    },
                    icon: const Icon(
                      Icons.route_outlined,
                      size: AppDesignTokens.iconMedium,
                    ),
                    label: const Text('单章路由预设'),
                  ),
                  OutlinedButton(
                    key: SettingsShellPage.addRouteButtonKey,
                    onPressed: () => showRouteDialog(
                      context: context,
                      settingsStore: ref.read(appSettingsStoreProvider),
                    ),
                    child: const Text('添加路由'),
                  ),
                ],
              ),
              const SizedBox(height: AppDesignTokens.space12),
              Text(
                '路由规则',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: palette.foregroundPrimary,
                  fontWeight: AppDesignTokens.weightSemibold,
                ),
              ),
              const SizedBox(height: AppDesignTokens.space8),
              if (settings.requestProviderRoutes.isEmpty)
                Text('暂无路由规则。', style: theme.textTheme.bodySmall)
              else
                for (final route in settings.requestProviderRoutes) ...[
                  SettingsRouteCard(
                    route: route,
                    profiles: settings.providerProfiles,
                    onEdit: () => showRouteDialog(
                      context: context,
                      settingsStore: ref.read(appSettingsStoreProvider),
                      existing: route,
                    ),
                    onDelete: () {
                      ref
                          .read(appSettingsStoreProvider)
                          .removeRequestProviderRoute(route.traceNamePattern);
                    },
                  ),
                  const SizedBox(height: AppDesignTokens.space8),
                ],
              const SizedBox(height: AppDesignTokens.space8),
              InkWell(
                borderRadius: AppDesignTokens.borderRadiusSmall,
                onTap: () => setState(
                  () => _showAdvancedNetwork = !_showAdvancedNetwork,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(
                        _showAdvancedNetwork
                            ? Icons.expand_less
                            : Icons.expand_more,
                        size: 18,
                        color: palette.secondaryText,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '请求超时与并发设置（默认无需修改）',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.secondaryText,
                          fontWeight: AppDesignTokens.weightMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_showAdvancedNetwork) ...[
                const SizedBox(height: AppDesignTokens.space8),
                Wrap(
                  spacing: AppDesignTokens.space12,
                  runSpacing: AppDesignTokens.space12,
                  children: [
                    SizedBox(
                      width: 140,
                      child: SettingsFieldInputBox(
                        label: '连接超时',
                        controller: _connectTimeoutController,
                        fieldKey: SettingsShellPage.connectTimeoutFieldKey,
                        suffix: 'ms',
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 140,
                      child: SettingsFieldInputBox(
                        label: '发送超时',
                        controller: _sendTimeoutController,
                        fieldKey: SettingsShellPage.sendTimeoutFieldKey,
                        suffix: 'ms',
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 140,
                      child: SettingsFieldInputBox(
                        label: '接收超时',
                        controller: _receiveTimeoutController,
                        fieldKey: SettingsShellPage.receiveTimeoutFieldKey,
                        suffix: 'ms',
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 140,
                      child: SettingsFieldInputBox(
                        label: '并发上限',
                        controller: _maxConcurrentRequestsController,
                        fieldKey:
                            SettingsShellPage.maxConcurrentRequestsFieldKey,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ] else if (settingsStore.hasPersistenceIssue ||
            statusTitle != null) ...[
          const SizedBox(height: AppDesignTokens.space12),
          _buildConnectionActions(
            showSave: false,
            feedbackColor: feedbackColor,
            canSaveConfigurationUi: canSaveConfigurationUi,
            parsedConnectTimeout: parsedConnectTimeout,
            parsedSendTimeout: parsedSendTimeout,
            parsedReceiveTimeout: parsedReceiveTimeout,
            statusTitle: statusTitle,
            diagnosticReport: diagnosticReport,
          ),
          if (diagnosticReport == null &&
              statusMessage != null &&
              statusMessage.isNotEmpty) ...[
            const SizedBox(height: AppDesignTokens.space8),
            Semantics(
              liveRegion: true,
              child: Text(
                statusMessage,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: statusTitle == null ? null : feedbackColor,
                ),
              ),
            ),
          ],
        ],
      ],
    );

    final rightColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: '外观（即时生效）',
          children: [
            Wrap(
              spacing: AppDesignTokens.space8,
              runSpacing: AppDesignTokens.space8,
              children: [
                SettingsChoiceButton(
                  buttonKey: SettingsShellPage.themeLightButtonKey,
                  label: '浅色',
                  selected:
                      settings.themePreference == AppThemePreference.light,
                  onTap: () {
                    ref
                        .read(appSettingsStoreProvider)
                        .setThemePreference(AppThemePreference.light);
                  },
                ),
                SettingsChoiceButton(
                  buttonKey: SettingsShellPage.themeDarkButtonKey,
                  label: '深色',
                  selected: settings.themePreference == AppThemePreference.dark,
                  onTap: () {
                    ref
                        .read(appSettingsStoreProvider)
                        .setThemePreference(AppThemePreference.dark);
                  },
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: AppDesignTokens.space12),
        SettingsWorkbenchPreferences(store: settingsStore),
        const SizedBox(height: AppDesignTokens.space12),
        SettingsGroup(
          title: '新手教程',
          subtitle: '下次进入工作台时重新显示 4 步互动教程卡片。',
          children: [
            OutlinedButton.icon(
              onPressed: () async {
                await ref
                    .read(appSettingsStoreProvider)
                    .setOnboardingCompleted(false);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已重置新手教程，返回工作台即可查看')),
                );
              },
              icon: const Icon(Icons.school_outlined, size: 16),
              label: const Text('重新显示新手教程'),
            ),
          ],
        ),
        const SizedBox(height: AppDesignTokens.space12),
        SettingsPluginManagement(host: pluginHost),
      ],
    );

    return LayoutBuilder(
      key: SettingsShellPage.providerConfigKey,
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 6, child: leftColumn),
              const SizedBox(width: AppDesignTokens.space16),
              Expanded(flex: 4, child: rightColumn),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            leftColumn,
            const SizedBox(height: AppDesignTokens.space16),
            rightColumn,
          ],
        );
      },
    );
  }

  Widget _buildConnectionActions({
    required bool showSave,
    required Color feedbackColor,
    required bool canSaveConfigurationUi,
    required int parsedConnectTimeout,
    required int parsedSendTimeout,
    required int parsedReceiveTimeout,
    required String? statusTitle,
    required String? diagnosticReport,
  }) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: AppDesignTokens.space8,
      runSpacing: AppDesignTokens.space8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (showSave)
          AppLoadingButton(
            key: SettingsShellPage.saveButtonKey,
            onPressed: canSaveConfigurationUi
                ? () async {
                    final currentTimeout = AppLlmTimeoutConfig(
                      connectTimeoutMs: parsedConnectTimeout,
                      sendTimeoutMs: parsedSendTimeout,
                      receiveTimeoutMs: parsedReceiveTimeout,
                    );
                    final currentMaxConcurrentRequests =
                        int.tryParse(
                          _maxConcurrentRequestsController.text.trim(),
                        ) ??
                        0;
                    await ref
                        .read(appSettingsStoreProvider)
                        .saveWithFeedback(
                          providerName: _providerController.text.trim(),
                          baseUrl: _baseUrlController.text.trim(),
                          model: _modelController.text.trim(),
                          apiKey: _apiKeyController.text.trim(),
                          timeout: currentTimeout,
                          maxConcurrentRequests: currentMaxConcurrentRequests,
                        );
                    if (!mounted) return;
                    _synchronizeControllers(
                      ref.read(appSettingsStoreProvider).snapshot,
                    );
                  }
                : null,
            child: const Text('保存配置'),
          ),
        if (ref.read(appSettingsStoreProvider).canRetrySecureStoreAccess)
          OutlinedButton(
            key: SettingsShellPage.retrySecureStoreButtonKey,
            onPressed: _retrySecureStoreAccess,
            child: const Text('重试配置'),
          ),
        if (diagnosticReport != null)
          OutlinedButton(
            key: SettingsShellPage.copyDiagnosticButtonKey,
            onPressed: () =>
                copyDiagnosticToClipboard(context, diagnosticReport),
            child: const Text('复制诊断'),
          ),
        if (statusTitle != null)
          Text(
            statusTitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: feedbackColor,
              fontWeight: AppDesignTokens.weightSemibold,
            ),
          ),
      ],
    );
  }

  Future<void> _retrySecureStoreAccess() async {
    final settingsStore = ref.read(appSettingsStoreProvider);
    final issue = settingsStore.activePersistenceIssue;
    if (issue == AppSettingsPersistenceIssue.none) {
      return;
    }

    if (issue == AppSettingsPersistenceIssue.fileReadFailed) {
      final previous = settingsStore.snapshot;
      await settingsStore.retrySecureStoreAccess();
      if (!mounted) return;
      final recovered = settingsStore.snapshot;
      _synchronizeRecoveredApiKey(recovered);
      if (_acpPathController.text.trim() == previous.acpExecutablePath &&
          recovered.acpExecutablePath != previous.acpExecutablePath) {
        _acpPathController.text = recovered.acpExecutablePath;
      }
      if (_acpModelController.text.trim() == previous.acpModel &&
          recovered.acpModel != previous.acpModel) {
        _acpModelController.text = recovered.acpModel;
      }
      return;
    }

    if (settingsStore.snapshot.aiConnectionMode != AiConnectionMode.byok) {
      await settingsStore.retrySecureStoreAccess();
      return;
    }

    await settingsStore.retrySecureStoreAccessWithValues(
      providerName: _providerController.text.trim(),
      baseUrl: _baseUrlController.text.trim(),
      model: _modelController.text.trim(),
      apiKey: _apiKeyController.text.trim(),
      timeout: AppLlmTimeoutConfig(
        connectTimeoutMs:
            int.tryParse(_connectTimeoutController.text.trim()) ?? 0,
        sendTimeoutMs: int.tryParse(_sendTimeoutController.text.trim()) ?? 0,
        receiveTimeoutMs:
            int.tryParse(_receiveTimeoutController.text.trim()) ?? 0,
      ),
      maxConcurrentRequests:
          int.tryParse(_maxConcurrentRequestsController.text.trim()) ?? 0,
    );
  }

  bool _isFormDirty(AppSettingsSnapshot settings) {
    return switch (settings.aiConnectionMode) {
      AiConnectionMode.n0velAccountFree => false,
      AiConnectionMode.acp =>
        (_draftAcpAgent ?? settings.acpAgent) != settings.acpAgent ||
            _acpPathController.text.trim() != settings.acpExecutablePath ||
            _acpModelController.text.trim() != settings.acpModel,
      AiConnectionMode.byok =>
        _providerController.text.trim() != settings.providerName ||
            _baseUrlController.text.trim() != settings.baseUrl ||
            _modelController.text.trim() != settings.model ||
            _apiKeyController.text.trim() != settings.apiKey ||
            _connectTimeoutController.text.trim() !=
                settings.timeout.connectTimeoutMs.toString() ||
            _sendTimeoutController.text.trim() !=
                settings.timeout.sendTimeoutMs.toString() ||
            _receiveTimeoutController.text.trim() !=
                settings.timeout.receiveTimeoutMs.toString() ||
            _maxConcurrentRequestsController.text.trim() !=
                settings.maxConcurrentRequests.toString(),
    };
  }

  void _synchronizeControllers(AppSettingsSnapshot settings) {
    _providerController.text = settings.providerName;
    _baseUrlController.text = settings.baseUrl;
    _modelController.text = settings.model;
    _apiKeyController.text = settings.apiKey;
    _connectTimeoutController.text = settings.timeout.connectTimeoutMs
        .toString();
    _sendTimeoutController.text = settings.timeout.sendTimeoutMs.toString();
    _receiveTimeoutController.text = settings.timeout.receiveTimeoutMs
        .toString();
    _maxConcurrentRequestsController.text = settings.maxConcurrentRequests
        .toString();
  }

  void _synchronizeRecoveredApiKey(AppSettingsSnapshot settings) {
    if (_apiKeyController.text == settings.apiKey) {
      return;
    }
    _apiKeyController.text = settings.apiKey;
    _apiKeyController.selection = TextSelection.collapsed(
      offset: settings.apiKey.length,
    );
  }

  void _testProfileConnection(AppLlmProviderProfile profile) {
    final settingsStore = ref.read(appSettingsStoreProvider);
    settingsStore.testConnection(
      baseUrl: profile.baseUrl,
      model: profile.model,
      apiKey: profile.apiKey,
      providerName: profile.providerName,
      timeout: const AppLlmTimeoutConfig.uniform(30000),
    );
  }

  Color _feedbackColor(AppSettingsFeedbackTone tone) {
    final palette = desktopPalette(context);
    return switch (tone) {
      AppSettingsFeedbackTone.info => palette.info,
      AppSettingsFeedbackTone.success => palette.success,
      AppSettingsFeedbackTone.error => palette.danger,
    };
  }
}

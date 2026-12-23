import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/llm/app_llm_client.dart';
import '../../../app/llm/app_llm_model_discovery.dart';
import '../../../app/state/app_settings_storage.dart';
import '../../../app/state/app_settings_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/app_dialog.dart';
import '../../../app/widgets/app_loading_state.dart';
import '../../../app/widgets/desktop_shell.dart';
import 'settings_dialogs.dart';
import 'settings_shell_components.dart';
import '../../workbench/presentation/workbench_onboarding_tour.dart';

enum _SettingsTab {
  ai('AI 连接', Icons.auto_awesome_outlined),
  appearance('外观与排版', Icons.palette_outlined),
  routing('高级设置', Icons.tune_outlined),
  plugins('插件', Icons.extension_outlined);

  const _SettingsTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

class _QuickProviderPreset {
  const _QuickProviderPreset({
    required this.label,
    required this.providerName,
    required this.baseUrl,
    required this.model,
    this.autoDiscoverOnSelect = false,
  });

  final String label;
  final String providerName;
  final String baseUrl;
  final String model;
  final bool autoDiscoverOnSelect;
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
    autoDiscoverOnSelect: true,
  ),
];

class SettingsShellPage extends ConsumerStatefulWidget {
  const SettingsShellPage({super.key});

  static const providerConfigKey = ValueKey<String>('settings-provider-config');
  static const baseUrlFieldKey = ValueKey<String>('settings-base-url-field');
  static const modelFieldKey = ValueKey<String>('settings-model-field');
  static const apiKeyFieldKey = ValueKey<String>('settings-api-key-field');
  static const discoverModelsButtonKey = ValueKey<String>(
    'settings-discover-models-button',
  );
  static const tabAiKey = ValueKey<String>('settings-tab-ai');
  static const tabAppearanceKey = ValueKey<String>('settings-tab-appearance');
  static const tabRoutingKey = ValueKey<String>('settings-tab-routing');
  static const tabPluginsKey = ValueKey<String>('settings-tab-plugins');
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
  static const themeBlackHoleButtonKey = ValueKey<String>(
    'settings-theme-black-hole',
  );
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

class _SettingsShellPageState extends ConsumerState<SettingsShellPage> {
  static const _maxContentWidth = 920.0;
  static const _header = DesktopHeaderBar(title: '设置', showBackButton: true);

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
  _SettingsTab _activeTab = _SettingsTab.ai;
  AcpAgent? _draftAcpAgent;
  bool _hydratedFromStore = false;
  bool _apiKeyVisible = false;
  bool _discoveringModels = false;
  bool _savingConfiguration = false;
  final Set<String> _testingProfileIds = <String>{};
  List<String> _discoveredModels = const <String>[];
  String? _discoveryError;
  int _discoveryRequestSerial = 0;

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

  Future<void> _discoverModels() async {
    final requestId = ++_discoveryRequestSerial;
    setState(() {
      _discoveringModels = true;
      _discoveryError = null;
    });
    final result = await discoverAvailableModels(
      baseUrl: _baseUrlController.text.trim(),
      apiKey: _apiKeyController.text.trim(),
    );
    if (!mounted || requestId != _discoveryRequestSerial) return;
    setState(() {
      _discoveringModels = false;
      if (result.succeeded) {
        _discoveredModels = result.models;
        _discoveryError = null;
        if (_modelController.text.trim().isEmpty && result.models.isNotEmpty) {
          _modelController.text = result.models.first;
        }
      } else {
        _discoveredModels = const <String>[];
        _discoveryError = result.errorMessage;
      }
    });
  }

  void _applyQuickPreset(_QuickProviderPreset preset) {
    setState(() {
      _providerController.text = preset.providerName;
      _baseUrlController.text = preset.baseUrl;
      _modelController.text = preset.model;
      _discoveredModels = const <String>[];
      _discoveryError = null;
    });
    if (preset.autoDiscoverOnSelect) {
      _discoverModels();
    }
  }

  Key _tabKey(_SettingsTab tab) => switch (tab) {
    _SettingsTab.ai => SettingsShellPage.tabAiKey,
    _SettingsTab.appearance => SettingsShellPage.tabAppearanceKey,
    _SettingsTab.routing => SettingsShellPage.tabRoutingKey,
    _SettingsTab.plugins => SettingsShellPage.tabPluginsKey,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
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
    final connectionTestProviderName = showConnectionTestStatus
        ? connectionTestState.providerName?.trim()
        : null;
    final statusStripText = statusTitle == null
        ? null
        : connectionTestProviderName == null ||
              connectionTestProviderName.isEmpty
        ? statusTitle
        : '$statusTitle · $connectionTestProviderName';
    final connectionTestRunning =
        showConnectionTestStatus &&
        connectionTestState.status == AppSettingsConnectionTestStatus.running;

    final activeContent = switch (_activeTab) {
      _SettingsTab.ai => _buildAiTab(
        context: context,
        theme: theme,
        palette: palette,
        settingsStore: settingsStore,
        settings: settings,
        feedbackColor: feedbackColor,
        parsedConnectTimeout: parsedConnectTimeout,
        parsedSendTimeout: parsedSendTimeout,
        parsedReceiveTimeout: parsedReceiveTimeout,
        canSaveConfigurationUi: canSaveConfigurationUi,
        statusTitle: statusTitle,
        statusMessage: statusMessage,
        diagnosticReport: diagnosticReport,
        connectionTestProviderName: connectionTestProviderName,
        connectionTestRunning: connectionTestRunning,
      ),
      _SettingsTab.appearance => _buildAppearanceTab(
        context: context,
        settingsStore: settingsStore,
        settings: settings,
      ),
      _SettingsTab.routing => _buildRoutingTab(
        context: context,
        theme: theme,
        palette: palette,
        settingsStore: settingsStore,
        settings: settings,
        feedbackColor: feedbackColor,
        parsedConnectTimeout: parsedConnectTimeout,
        parsedSendTimeout: parsedSendTimeout,
        parsedReceiveTimeout: parsedReceiveTimeout,
        canSaveConfigurationUi: canSaveConfigurationUi,
        statusTitle: statusTitle,
        statusMessage: statusMessage,
        diagnosticReport: diagnosticReport,
        connectionTestProviderName: connectionTestProviderName,
        connectionTestRunning: connectionTestRunning,
      ),
      _SettingsTab.plugins => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [SettingsPluginManagement(settings: settingsStore)],
      ),
    };

    return PopScope(
      canPop: !_isFormDirty(settings),
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final shouldLeave = await showAppConfirmDialog(
          context: context,
          title: '未保存的修改',
          description: '当前设置有未保存的修改，确定要离开吗？',
          cancelText: '继续编辑',
          confirmText: '离开',
          isDestructive: true,
        );
        if (shouldLeave && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: DesktopShellFrame(
        header: _header,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final horizontal = constraints.maxWidth < 720 ? 16.0 : 28.0;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: EdgeInsets.symmetric(horizontal: horizontal),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: palette.border)),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final tab in _SettingsTab.values)
                          _buildTabButton(
                            context: context,
                            palette: palette,
                            theme: theme,
                            tab: tab,
                            selected: _activeTab == tab,
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      horizontal,
                      20,
                      horizontal,
                      48,
                    ),
                    children: [
                      Align(
                        alignment: Alignment.topLeft,
                        child: ConstrainedBox(
                          key: SettingsShellPage.providerConfigKey,
                          constraints: const BoxConstraints(
                            maxWidth: _maxContentWidth,
                          ),
                          child: activeContent,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
        statusBar: DesktopStatusStrip(
          leftText: statusStripText ?? '配置保存在本地 · 导出包不包含接口密钥',
        ),
      ),
    );
  }

  Widget _buildTabButton({
    required BuildContext context,
    required DesktopPalette palette,
    required ThemeData theme,
    required _SettingsTab tab,
    required bool selected,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: _tabKey(tab),
        onTap: () => setState(() => _activeTab = tab),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? appImpastoVermilion : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                tab.icon,
                size: 16,
                color: selected
                    ? palette.foregroundPrimary
                    : palette.secondaryText,
              ),
              const SizedBox(width: 6),
              Text(
                tab.label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: selected
                      ? palette.foregroundPrimary
                      : palette.secondaryText,
                  fontWeight: selected
                      ? AppDesignTokens.weightSemibold
                      : AppDesignTokens.weightRegular,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAiTab({
    required BuildContext context,
    required ThemeData theme,
    required DesktopPalette palette,
    required AppSettingsStore settingsStore,
    required AppSettingsSnapshot settings,
    required Color feedbackColor,
    required int parsedConnectTimeout,
    required int parsedSendTimeout,
    required int parsedReceiveTimeout,
    required bool canSaveConfigurationUi,
    required String? statusTitle,
    required String? statusMessage,
    required String? diagnosticReport,
    required String? connectionTestProviderName,
    required bool connectionTestRunning,
  }) {
    final showByok = settings.aiConnectionMode == AiConnectionMode.byok;
    return Column(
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
            subtitle: '点选常用服务自动填入地址，或点击「自动发现模型」从接口拉取可用模型列表。',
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
                      label: '接口地址',
                      controller: _baseUrlController,
                      fieldKey: SettingsShellPage.baseUrlFieldKey,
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
                      label: '模型',
                      controller: _modelController,
                      fieldKey: SettingsShellPage.modelFieldKey,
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
              const SizedBox(height: AppDesignTokens.space12),
              _buildModelDiscoveryRow(theme, palette),
              const SizedBox(height: AppDesignTokens.space16),
              _buildConnectionActions(
                showSave: true,
                feedbackColor: feedbackColor,
                canSaveConfigurationUi: canSaveConfigurationUi,
                parsedConnectTimeout: parsedConnectTimeout,
                parsedSendTimeout: parsedSendTimeout,
                parsedReceiveTimeout: parsedReceiveTimeout,
                statusTitle: statusTitle,
                statusMessage: statusMessage,
                diagnosticReport: diagnosticReport,
                connectionTestProviderName: connectionTestProviderName,
                connectionTestRunning: connectionTestRunning,
              ),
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
            statusMessage: statusMessage,
            diagnosticReport: diagnosticReport,
            connectionTestProviderName: connectionTestProviderName,
            connectionTestRunning: connectionTestRunning,
          ),
        ],
      ],
    );
  }

  Widget _buildModelDiscoveryRow(ThemeData theme, DesktopPalette palette) {
    final visibleModels = _discoveredModels.take(10).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              key: SettingsShellPage.discoverModelsButtonKey,
              onPressed: _discoveringModels ? null : _discoverModels,
              icon: _discoveringModels
                  ? const AppLoadingIndicator(
                      variant: AppLoadingVariant.inline,
                      size: 14,
                      strokeWidth: 2,
                    )
                  : const Icon(Icons.travel_explore_outlined, size: 16),
              label: Text(_discoveringModels ? '正在发现模型…' : '自动发现模型'),
            ),
            if (_discoveredModels.length > visibleModels.length)
              PopupMenuButton<String>(
                tooltip: '查看全部已发现模型',
                onSelected: (modelId) {
                  setState(() => _modelController.text = modelId);
                },
                itemBuilder: (context) => [
                  for (final id in _discoveredModels)
                    PopupMenuItem(value: id, child: Text(id)),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: palette.buttonSecondaryFill,
                    border: Border.all(color: palette.buttonSecondaryBorder),
                    borderRadius: AppDesignTokens.borderRadiusSmall,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '全部 ${_discoveredModels.length} 个模型',
                        style: theme.textTheme.labelMedium,
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.keyboard_arrow_down,
                        size: 16,
                        color: palette.secondaryText,
                      ),
                    ],
                  ),
                ),
              ),
            if (_discoveredModels.isNotEmpty)
              Text(
                '已发现 ${_discoveredModels.length} 个可用模型，点选即可填入',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.success,
                ),
              ),
          ],
        ),
        if (_discoveryError != null) ...[
          const SizedBox(height: 6),
          Text(
            _discoveryError!,
            style: theme.textTheme.bodySmall?.copyWith(color: palette.danger),
          ),
        ],
        if (visibleModels.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final modelId in visibleModels)
                SettingsChoiceButton(
                  label: modelId,
                  selected: _modelController.text.trim() == modelId,
                  onTap: () => setState(() => _modelController.text = modelId),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildAppearanceTab({
    required BuildContext context,
    required AppSettingsStore settingsStore,
    required AppSettingsSnapshot settings,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SettingsGroup(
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
                            settings.themePreference ==
                            AppThemePreference.light,
                        onTap: () {
                          ref
                              .read(appSettingsStoreProvider)
                              .setThemePreference(AppThemePreference.light);
                        },
                      ),
                      SettingsChoiceButton(
                        buttonKey: SettingsShellPage.themeDarkButtonKey,
                        label: '深色',
                        selected:
                            settings.themePreference == AppThemePreference.dark,
                        onTap: () {
                          ref
                              .read(appSettingsStoreProvider)
                              .setThemePreference(AppThemePreference.dark);
                        },
                      ),
                      SettingsChoiceButton(
                        buttonKey: SettingsShellPage.themeBlackHoleButtonKey,
                        label: '黑洞星河',
                        selected:
                            settings.themePreference ==
                            AppThemePreference.blackHole,
                        onTap: () {
                          ref
                              .read(appSettingsStoreProvider)
                              .setThemePreference(AppThemePreference.blackHole);
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppDesignTokens.space12),
            Expanded(
              child: SettingsGroup(
                title: '使用指南',
                children: [
                  OutlinedButton.icon(
                    onPressed: () => showOnboardingCarouselDialog(context),
                    icon: const Icon(Icons.school_outlined, size: 16),
                    label: const Text('查看使用指南'),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppDesignTokens.space12),
        SettingsWorkbenchPreferences(store: settingsStore),
      ],
    );
  }

  Widget _buildRoutingTab({
    required BuildContext context,
    required ThemeData theme,
    required DesktopPalette palette,
    required AppSettingsStore settingsStore,
    required AppSettingsSnapshot settings,
    required Color feedbackColor,
    required int parsedConnectTimeout,
    required int parsedSendTimeout,
    required int parsedReceiveTimeout,
    required bool canSaveConfigurationUi,
    required String? statusTitle,
    required String? statusMessage,
    required String? diagnosticReport,
    required String? connectionTestProviderName,
    required bool connectionTestRunning,
  }) {
    final showByok = settings.aiConnectionMode == AiConnectionMode.byok;
    if (!showByok) {
      return SettingsGroup(
        title: '多模型与场景分配',
        subtitle: '当前未使用自有密钥模式。切换到「自有密钥」后，可为不同写作场景分别指定模型。',
        children: [
          OutlinedButton(
            onPressed: () => setState(() => _activeTab = _SettingsTab.ai),
            child: const Text('返回 AI 连接设置'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: '多模型服务配置',
          subtitle: '为不同 AI 阶段指定独立服务；未匹配时使用默认模型。',
          children: [
            if (settings.providerProfiles.isEmpty)
              Text('暂无额外模型服务。', style: theme.textTheme.bodySmall)
            else ...[
              for (final profile in settings.providerProfiles) ...[
                SettingsProfileCard(
                  profile: profile,
                  isPrimary: profile.id == 'primary',
                  isTesting: _testingProfileIds.contains(profile.id),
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
            const SizedBox(height: AppDesignTokens.space4),
            Wrap(
              spacing: AppDesignTokens.space8,
              runSpacing: AppDesignTokens.space8,
              children: [
                OutlinedButton.icon(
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
                  label: const Text('一键分配预设'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: AppDesignTokens.space12),
        SettingsGroup(
          title: '按场景分配模型',
          subtitle: '按写作任务分配不同模型服务，留空则统一使用默认模型。',
          children: [
            if (settings.requestProviderRoutes.isEmpty)
              Text('暂未单独分配，全部使用默认模型。', style: theme.textTheme.bodySmall)
            else ...[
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
            ],
            const SizedBox(height: AppDesignTokens.space4),
            OutlinedButton(
              key: SettingsShellPage.addRouteButtonKey,
              onPressed: () => showRouteDialog(
                context: context,
                settingsStore: ref.read(appSettingsStoreProvider),
              ),
              child: const Text('添加分配'),
            ),
          ],
        ),
        const SizedBox(height: AppDesignTokens.space12),
        SettingsGroup(
          title: '请求节奏（超时与并发）',
          subtitle: '建议先保持默认值；网络较慢时再放宽等待时间，修改后点击保存。',
          children: [
            Wrap(
              spacing: AppDesignTokens.space12,
              runSpacing: AppDesignTokens.space12,
              children: [
                SizedBox(
                  width: 156,
                  child: SettingsFieldInputBox(
                    label: '连接超时',
                    controller: _connectTimeoutController,
                    fieldKey: SettingsShellPage.connectTimeoutFieldKey,
                    suffix: 'ms',
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  ),
                ),
                SizedBox(
                  width: 156,
                  child: SettingsFieldInputBox(
                    label: '发送超时',
                    controller: _sendTimeoutController,
                    fieldKey: SettingsShellPage.sendTimeoutFieldKey,
                    suffix: 'ms',
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  ),
                ),
                SizedBox(
                  width: 156,
                  child: SettingsFieldInputBox(
                    label: '接收超时',
                    controller: _receiveTimeoutController,
                    fieldKey: SettingsShellPage.receiveTimeoutFieldKey,
                    suffix: 'ms',
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  ),
                ),
                SizedBox(
                  width: 156,
                  child: SettingsFieldInputBox(
                    label: '并发上限',
                    controller: _maxConcurrentRequestsController,
                    fieldKey: SettingsShellPage.maxConcurrentRequestsFieldKey,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
              statusMessage: statusMessage,
              diagnosticReport: diagnosticReport,
              connectionTestProviderName: connectionTestProviderName,
              connectionTestRunning: connectionTestRunning,
            ),
          ],
        ),
      ],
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
    required String? statusMessage,
    required String? diagnosticReport,
    required String? connectionTestProviderName,
    required bool connectionTestRunning,
  }) {
    final hasStatus =
        statusTitle != null ||
        (diagnosticReport == null &&
            statusMessage != null &&
            statusMessage.isNotEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppDesignTokens.space8,
          runSpacing: AppDesignTokens.space8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (showSave)
              AppLoadingButton(
                key: SettingsShellPage.saveButtonKey,
                isLoading: _savingConfiguration,
                onPressed: canSaveConfigurationUi && !_savingConfiguration
                    ? () async {
                        if (_savingConfiguration) return;
                        setState(() => _savingConfiguration = true);
                        try {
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
                                maxConcurrentRequests:
                                    currentMaxConcurrentRequests,
                              );
                          if (!mounted) return;
                          _synchronizeControllers(
                            ref.read(appSettingsStoreProvider).snapshot,
                          );
                        } finally {
                          if (mounted) {
                            setState(() => _savingConfiguration = false);
                          }
                        }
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
          ],
        ),
        if (hasStatus) ...[
          const SizedBox(height: AppDesignTokens.space8),
          _buildConnectionStatus(
            feedbackColor: feedbackColor,
            statusTitle: statusTitle,
            statusMessage: statusMessage,
            statusProviderName: connectionTestProviderName,
            diagnosticReport: diagnosticReport,
            running: connectionTestRunning,
          ),
        ],
      ],
    );
  }

  Widget _buildConnectionStatus({
    required Color feedbackColor,
    required String? statusTitle,
    required String? statusMessage,
    required String? statusProviderName,
    required String? diagnosticReport,
    required bool running,
  }) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final title = statusTitle;
    final providerName = statusProviderName?.trim();
    final hasMessage =
        diagnosticReport == null &&
        statusMessage != null &&
        statusMessage.isNotEmpty;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (running) ...[
                  const AppLoadingIndicator(
                    variant: AppLoadingVariant.inline,
                    size: 14,
                    strokeWidth: 2,
                  ),
                  const SizedBox(width: AppDesignTokens.space8),
                ],
                Flexible(
                  child: Text(
                    title,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: feedbackColor,
                      fontWeight: AppDesignTokens.weightSemibold,
                    ),
                  ),
                ),
              ],
            ),
          if (providerName != null && providerName.isNotEmpty) ...[
            const SizedBox(height: AppDesignTokens.space4),
            Text(
              '服务：$providerName',
              style: theme.textTheme.labelSmall?.copyWith(
                color: palette.secondaryText,
              ),
            ),
          ],
          if (hasMessage) ...[
            const SizedBox(height: AppDesignTokens.space4),
            Text(
              statusMessage,
              style: theme.textTheme.bodySmall?.copyWith(color: feedbackColor),
            ),
          ],
        ],
      ),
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

  Future<void> _testProfileConnection(AppLlmProviderProfile profile) async {
    if (!_testingProfileIds.add(profile.id)) return;
    final settingsStore = ref.read(appSettingsStoreProvider);
    setState(() {});
    try {
      await settingsStore.testConnection(
        baseUrl: profile.baseUrl,
        model: profile.model,
        apiKey: profile.apiKey,
        providerName: profile.providerName,
        timeout: const AppLlmTimeoutConfig.uniform(30000),
      );
    } finally {
      if (mounted) {
        setState(() => _testingProfileIds.remove(profile.id));
      } else {
        _testingProfileIds.remove(profile.id);
      }
    }
  }

  Color _feedbackColor(AppSettingsFeedbackTone tone) {
    final palette = desktopPalette(context);
    return switch (tone) {
      AppSettingsFeedbackTone.info => palette.secondaryText,
      AppSettingsFeedbackTone.success => palette.success,
      AppSettingsFeedbackTone.error => palette.danger,
    };
  }
}

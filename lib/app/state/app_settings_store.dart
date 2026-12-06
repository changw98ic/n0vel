import 'dart:async';

import '../../features/account/data/account_auth_service.dart';
import '../../features/account/data/account_session_store.dart';
import '../../features/account/data/account_token_storage.dart';
import '../../features/account/domain/account_models.dart';
import '../events/app_event_bus.dart';
import '../logging/app_event_log.dart';
import '../llm/app_llm_client.dart';
import '../llm/app_llm_connection_router.dart';
import '../llm/app_llm_request_pool.dart';
import 'ai_request_service.dart';
import 'app_settings_provider_management.dart';
import 'app_settings_store_ai_routing.dart';
import 'app_settings_store_feedback.dart';
import 'app_settings_store_logging.dart';
import 'app_settings_store_retry.dart';
import 'app_settings_store_save.dart';
import 'app_settings_store_utils.dart';
import 'app_settings_store_validation.dart';
import 'app_store_listenable.dart';
import 'app_settings_storage.dart';
import 'llm_provider_service.dart';
import '../../domain/prompt_language.dart';
import '../../features/story_generation/domain/contracts/settings_contract.dart';
import 'settings/settings_models.dart';

export 'settings/default_provider_config.dart';
export 'settings/settings_models.dart';

class AppSettingsStore extends AppStoreListenable
    with
        AppSettingsProviderManagement,
        AppSettingsStoreLogging,
        AppSettingsStoreSave,
        AppSettingsStoreRetry,
        AppSettingsStoreAiRouting
    implements
        StoryGenerationSettingsContract,
        StoryGenerationModelRouteIdentityProvider,
        StoryGenerationSinglePhysicalDispatchSettingsContract {
  AppSettingsStore({
    AppSettingsStorage? storage,
    AppLlmClient? llmClient,
    AppLlmRequestPool? requestPool,
    AppEventLog? eventLog,
    AppEventBus? eventBus,
    AppLlmCallTraceSink? llmTraceSink,
    FailoverEndpointGatewayProvider? failoverGatewayProvider,
    AccountSessionStore? accountSessionStore,
    Future<AcpAgent?> Function()? discoverAcpAgent,
  }) : _storage = storage ?? createDefaultAppSettingsStorage(),
       _llmClient = llmClient ?? createDefaultAppLlmClient(),
       _accountSessionStore = accountSessionStore,
       _requestPool = requestPool ?? AppLlmRequestPool(maxConcurrent: 3),
       _eventLog = eventLog ?? AppEventLog(),
       _eventBus = eventBus,
       _llmTraceSink = llmTraceSink,
       _providerService = LlmProviderService(
         maxConcurrentRequests: defaultMaxConcurrentRequests,
       ),
       _snapshot = const AppSettingsSnapshot(
         providerName: 'OpenAI 兼容服务',
         baseUrl: 'https://api.example.com/v1',
         model: 'gpt-4.1-mini',
         apiKey: '',
         timeout: AppLlmTimeoutConfig.defaults,
         maxConcurrentRequests: defaultMaxConcurrentRequests,
         maxTokens: AppLlmChatRequest.unlimitedMaxTokens,
         hasApiKey: false,
         themePreference: AppThemePreference.light,
       ) {
    _aiRequestService = AiRequestService(
      llmClient: _llmClient,
      llmTraceSink: _llmTraceSink,
      eventLog: _eventLog,
      failoverGatewayProvider: failoverGatewayProvider,
    );
    _accountSessionStore?.addListener(_notifyAccountSessionChanged);
    _restoreFuture = _restore().then((_) {
      _restoreFinished = true;
      notifyListeners();
      if (discoverAcpAgent != null && canAutoDiscoverAcp) {
        unawaited(_configureDiscoveredAcpAgent(discoverAcpAgent));
      }
    });
  }

  final AppSettingsStorage _storage;
  final AppLlmClient _llmClient;
  final AccountSessionStore? _accountSessionStore;
  final AppLlmRequestPool _requestPool;
  final AppEventLog _eventLog;
  final AppEventBus? _eventBus;
  final AppLlmCallTraceSink? _llmTraceSink;
  final LlmProviderService _providerService;
  late final AiRequestService _aiRequestService;
  AppSettingsSnapshot _snapshot;
  AppSettingsFeedback _feedback = const AppSettingsFeedback();
  AppSettingsConnectionTestState _connectionTestState =
      const AppSettingsConnectionTestState.idle();
  AppSettingsPersistenceIssue _activePersistenceIssue =
      AppSettingsPersistenceIssue.none;
  String? _activePersistenceSummary;
  String? _activePersistenceDetail;
  bool _hasLocalMutations = false;
  late final Future<void> _restoreFuture;
  bool _restoreFinished = false;
  Future<void>? _pendingWorkspacePreferences;

  bool get isReady => _restoreFinished;
  bool _manualSettingsChanged = false;
  AcpStartupDiscoveryState _startupDiscoveryState =
      const AcpStartupDiscoveryState();

  AcpStartupDiscoveryState get startupDiscoveryState => _startupDiscoveryState;

  bool get hasConfiguredAi => switch (_snapshot.aiConnectionMode) {
    AiConnectionMode.acp => true,
    AiConnectionMode.n0velAccountFree => true,
    AiConnectionMode.byok =>
      _snapshot.apiKey.trim().isNotEmpty ||
          _aiRequestService.isLocalCompatibleEndpoint(_snapshot.baseUrl),
  };

  bool get canAutoDiscoverAcp =>
      isReady &&
      supportsAcpConnection &&
      !hasConfiguredAi &&
      _activePersistenceIssue != AppSettingsPersistenceIssue.fileReadFailed &&
      !_manualSettingsChanged &&
      !_discoveryStopped;
  bool _discoveryStopped = false;

  void reportStartupDiscoveryProbing(AcpAgent agent) {
    if (!canAutoDiscoverAcp) return;
    final checked = _startupDiscoveryState.checkedAgents.contains(agent)
        ? _startupDiscoveryState.checkedAgents
        : List<AcpAgent>.unmodifiable([
            ..._startupDiscoveryState.checkedAgents,
            agent,
          ]);
    _startupDiscoveryState = _startupDiscoveryState.copyWith(
      phase: AcpStartupDiscoveryPhase.probing,
      currentAgent: agent,
      checkedAgents: checked,
      dismissed: false,
    );
    notifyListeners();
  }

  void dismissStartupDiscoveryBanner() {
    if (_startupDiscoveryState.dismissed) return;
    _startupDiscoveryState = _startupDiscoveryState.copyWith(dismissed: true);
    notifyListeners();
  }

  Future<void> quiesceLlmDispatches() =>
      _aiRequestService.quiescePhysicalDispatches();

  @override
  Future<void> quiescePersistence() async {
    _discoveryStopped = true;
    await _pendingWorkspacePreferences;
    await quiesceLlmDispatches();
    await super.quiescePersistence();
  }

  @override
  AppSettingsSnapshot get storeSnapshot => _snapshot;
  @override
  set storeSnapshot(AppSettingsSnapshot value) => _snapshot = value;
  @override
  bool get storeHasLocalMutations => _hasLocalMutations;
  @override
  set storeHasLocalMutations(bool value) => _hasLocalMutations = value;
  @override
  AppSettingsFeedback get storeFeedback => _feedback;
  @override
  set storeFeedback(AppSettingsFeedback value) => _feedback = value;
  @override
  LlmProviderService get storeProviderService => _providerService;
  @override
  String get storeManagedAccountModel =>
      _accountSessionStore?.snapshot.quota?.allowedModels.firstOrNull ?? '';
  @override
  String get storeManagedAccountGatewayUrl =>
      _accountSessionStore?.snapshot.gatewayBaseUrl ??
      _snapshot.accountGatewayUrl;
  @override
  AiRequestService get storeAiRequestService => _aiRequestService;
  @override
  AppEventBus? get storeEventBus => _eventBus;
  @override
  AppLlmRequestPool get storeRequestPool => _requestPool;
  @override
  AppEventLog get storeEventLog => _eventLog;
  @override
  AppSettingsPersistenceIssue get storeActivePersistenceIssue =>
      _activePersistenceIssue;
  @override
  set storeActivePersistenceIssue(AppSettingsPersistenceIssue value) =>
      _activePersistenceIssue = value;
  @override
  String? get storeActivePersistenceSummary => _activePersistenceSummary;
  @override
  set storeActivePersistenceSummary(String? value) =>
      _activePersistenceSummary = value;
  @override
  String? get storeActivePersistenceDetail => _activePersistenceDetail;
  @override
  set storeActivePersistenceDetail(String? value) =>
      _activePersistenceDetail = value;
  @override
  AppSettingsConnectionTestState get storeConnectionTestState =>
      _connectionTestState;
  @override
  set storeConnectionTestState(AppSettingsConnectionTestState value) =>
      _connectionTestState = value;
  @override
  AppSettingsStorage get storeStorage => _storage;
  @override
  Future<AppSettingsSaveResult> storePersist() => _persist();
  @override
  void storeSyncRequestPoolLimits() => _syncRequestPoolLimits();
  @override
  Future<AppSettingsSaveResult> storeSave({
    required String providerName,
    required String baseUrl,
    required String model,
    required String apiKey,
    required AppLlmTimeoutConfig timeout,
    int? maxConcurrentRequests,
    int? maxTokens,
    bool notify = true,
  }) {
    return save(
      providerName: providerName,
      baseUrl: baseUrl,
      model: model,
      apiKey: apiKey,
      timeout: timeout,
      maxConcurrentRequests: maxConcurrentRequests,
      maxTokens: maxTokens,
      notify: notify,
    );
  }

  @override
  bool storeIsSupportedModel(String model) => isSupportedModelFromUtils(model);
  @override
  AppLlmRequestPool storeRequestPoolForProfile(String? providerProfileId) {
    if (providerProfileId == null ||
        providerProfileId.isEmpty ||
        providerProfileId == 'primary') {
      return _requestPool;
    }
    return _providerService.requestPoolForProfile(providerProfileId);
  }

  @override
  PromptLanguage get promptLanguage => _snapshot.promptLanguage;

  AppSettingsSnapshot get snapshot => _snapshot;
  Set<String> get enabledPluginIds => _snapshot.enabledPluginIds;
  AppSettingsFeedback get feedback => _feedback;
  AppSettingsConnectionTestState get connectionTestState =>
      _connectionTestState;
  AppSettingsPersistenceIssue get activePersistenceIssue =>
      _activePersistenceIssue;
  bool get hasPersistenceIssue =>
      _activePersistenceIssue != AppSettingsPersistenceIssue.none;
  bool get hasValidBaseUrl {
    final uri = Uri.tryParse(_snapshot.baseUrl.trim());
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.hasAuthority;
  }

  bool get hasModel => _snapshot.model.trim().isNotEmpty;
  bool get _allowsEmptyApiKey =>
      _aiRequestService.isLocalCompatibleEndpoint(_snapshot.baseUrl);
  bool get _hasRequiredApiKey =>
      _snapshot.apiKey.trim().isNotEmpty || _allowsEmptyApiKey;

  bool isSupportedModel(String model) => isSupportedModelFromUtils(model);

  bool get hasSupportedModel =>
      isSupportedModel(_snapshot.model) || _allowsEmptyApiKey;
  bool get _hasReadyByokConfiguration =>
      _hasRequiredApiKey && hasValidBaseUrl && hasModel && hasSupportedModel;

  bool get hasReadyConfiguration => switch (_snapshot.aiConnectionMode) {
    AiConnectionMode.byok => _hasReadyByokConfiguration,
    AiConnectionMode.acp => supportsAcpConnection,
    AiConnectionMode.n0velAccountFree =>
      _accountSessionStore?.snapshot.status == AccountAuthStatus.signedIn,
  };

  bool get hasAnyReadyConfiguration => switch (_snapshot.aiConnectionMode) {
    AiConnectionMode.byok =>
      _hasReadyByokConfiguration ||
          _snapshot.providerProfiles.any(
            (p) => _providerService.isUsableProfile(
              p,
              isLocalCompatibleEndpoint:
                  _aiRequestService.isLocalCompatibleEndpoint,
            ),
          ),
    _ => hasReadyConfiguration,
  };
  bool get canRunConnectionTest => _hasReadyByokConfiguration;
  bool get canSaveConfiguration => _hasReadyByokConfiguration;
  bool get canRetrySecureStoreAccess =>
      _activePersistenceIssue == AppSettingsPersistenceIssue.fileReadFailed ||
      _activePersistenceIssue == AppSettingsPersistenceIssue.fileWriteFailed;
  AppSettingsDiagnostic? get diagnostic {
    if (!hasPersistenceIssue ||
        _feedback.title == null ||
        _activePersistenceSummary == null) {
      return null;
    }
    return AppSettingsDiagnostic(
      issueCode: issueCode(_activePersistenceIssue),
      title: _feedback.title!,
      summary: _activePersistenceSummary!,
      detail: _activePersistenceDetail,
    );
  }

  String? get diagnosticReport {
    return diagnostic?.report;
  }

  void _syncRequestPoolLimits() {
    final limit = _snapshot.maxConcurrentRequests;
    _requestPool.maxConcurrent = limit;
    final activeProfileIds = [
      for (final profile in _snapshot.providerProfiles) profile.id,
    ];
    _providerService.syncPoolLimits(limit, activeProfileIds);
  }

  Future<AppSettingsSaveResult> setThemePreference(
    AppThemePreference themePreference,
  ) => _updateWorkspacePreferences(
    (snapshot) => snapshot.copyWith(themePreference: themePreference),
    affectsAiConnection: false,
  );

  Future<AppSettingsSaveResult> setPromptLanguage(PromptLanguage language) =>
      _updateWorkspacePreferences(
        (snapshot) => snapshot.copyWith(promptLanguage: language),
        affectsAiConnection: false,
      );

  Future<AppSettingsSaveResult> updateEditorTypography({
    double? fontSize,
    double? lineHeight,
    double? maxWidth,
  }) => _updateWorkspacePreferences(
    (snapshot) => snapshot.copyWith(
      editorFontSize: fontSize,
      editorLineHeight: lineHeight,
      editorMaxWidth: maxWidth,
    ),
    affectsAiConnection: false,
  );

  Future<AppSettingsSaveResult> setDefaultFocusTier(String tier) =>
      _updateWorkspacePreferences(
        (snapshot) => snapshot.copyWith(defaultFocusTier: tier),
        affectsAiConnection: false,
      );

  Future<AppSettingsSaveResult> setAiConnectionMode(AiConnectionMode mode) =>
      _updateWorkspacePreferences(
        (snapshot) => snapshot.copyWith(aiConnectionMode: mode),
        publishBeforeSave: false,
      );

  Future<AppSettingsSaveResult> updateAcpSettings({
    AcpAgent? agent,
    String? executablePath,
    String? model,
  }) => _updateWorkspacePreferences((snapshot) {
    final changingAgent = agent != null && agent != snapshot.acpAgent;
    return snapshot.copyWith(
      acpAgent: agent,
      acpExecutablePath:
          executablePath?.trim() ??
          (changingAgent ? '' : snapshot.acpExecutablePath),
      acpModel: model?.trim() ?? (changingAgent ? '' : snapshot.acpModel),
    );
  }, publishBeforeSave: false);

  Future<AppSettingsSaveResult> setAccountGatewayUrl(String url) async {
    final gateway = normalizeAccountGatewayBaseUrl(url);
    return _updateWorkspacePreferences(
      (snapshot) => snapshot.copyWith(accountGatewayUrl: gateway),
      publishBeforeSave: false,
    );
  }

  Future<AppSettingsSaveResult> setAutoChapterRatingEnabled(bool enabled) =>
      _updateWorkspacePreferences(
        (snapshot) => snapshot.copyWith(autoChapterRatingEnabled: enabled),
        affectsAiConnection: false,
      );

  Future<AppSettingsSaveResult> setHoverCardRequiresAlt(bool value) =>
      _updateWorkspacePreferences(
        (snapshot) => snapshot.copyWith(hoverCardRequiresAlt: value),
        affectsAiConnection: false,
      );

  Future<AppSettingsSaveResult> setOnboardingCompleted(bool value) =>
      _updateWorkspacePreferences(
        (snapshot) => snapshot.copyWith(onboardingCompleted: value),
        affectsAiConnection: false,
      );

  void _notifyAccountSessionChanged() {
    if (_snapshot.aiConnectionMode == AiConnectionMode.n0velAccountFree) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _discoveryStopped = true;
    _accountSessionStore?.removeListener(_notifyAccountSessionChanged);
    super.dispose();
  }

  Future<AppSettingsSaveResult> setPluginEnabled(
    String pluginId,
    bool enabled,
  ) => _updateWorkspacePreferences(
    (snapshot) {
      final enabledIds = {...snapshot.enabledPluginIds}..remove(pluginId);
      final disabledIds = {...snapshot.disabledPluginIds}..remove(pluginId);
      (enabled ? enabledIds : disabledIds).add(pluginId);
      return snapshot.copyWith(
        enabledPluginIds: enabledIds,
        disabledPluginIds: disabledIds,
      );
    },
    publishBeforeSave: !enabled,
    affectsAiConnection: false,
  );

  Future<AppSettingsSaveResult> _updateWorkspacePreferences(
    AppSettingsSnapshot Function(AppSettingsSnapshot) update, {
    bool publishBeforeSave = true,
    bool affectsAiConnection = true,
  }) => _serializeSettingsSave(() async {
    if (!_restoreFinished) await _restoreFuture;
    final previous = _snapshot;
    final next = update(previous);
    final hadLocalMutations = _hasLocalMutations;
    if (publishBeforeSave) {
      _hasLocalMutations = true;
      _snapshot = next;
    }

    var saved = false;
    try {
      if (publishBeforeSave) notifyListeners();
      final result = await _persist(next);
      saved = result.succeededWithoutWarnings;
      if (saved) {
        if (previous.accountGatewayUrl != next.accountGatewayUrl) {
          await _accountSessionStore?.setGatewayBaseUrl(next.accountGatewayUrl);
        }
        if (!publishBeforeSave) _snapshot = next;
        if (previous.aiConnectionMode == AiConnectionMode.byok &&
            next.aiConnectionMode != AiConnectionMode.byok) {
          await storeAiRequestService.quiesceFailoverGateways();
        }
        if (_llmClient case final AppLlmConnectionRouter router
            when previous.aiConnectionMode == AiConnectionMode.acp &&
                (next.aiConnectionMode != AiConnectionMode.acp ||
                    previous.acpAgent != next.acpAgent ||
                    previous.acpExecutablePath != next.acpExecutablePath)) {
          await router.shutdownAcpPath(
            previous.acpAgent,
            previous.acpExecutablePath,
          );
        }
      }
      return result;
    } finally {
      if (!saved && publishBeforeSave) {
        _snapshot = previous;
        _hasLocalMutations = hadLocalMutations;
      }
      if (!saved || !publishBeforeSave) notifyListeners();
    }
  }, manual: affectsAiConnection);

  @override
  Future<AppSettingsSaveResult> save({
    required String providerName,
    required String baseUrl,
    required String model,
    required String apiKey,
    AppLlmTimeoutConfig? timeout,
    int? timeoutMs,
    int? maxConcurrentRequests,
    int? maxTokens,
    List<AppLlmProviderProfile>? providerProfiles,
    List<AppLlmRequestProviderRoute>? requestProviderRoutes,
    bool notify = true,
  }) => _serializeSettingsSave(
    () => super.save(
      providerName: providerName,
      baseUrl: baseUrl,
      model: model,
      apiKey: apiKey,
      timeout: timeout,
      timeoutMs: timeoutMs,
      maxConcurrentRequests: maxConcurrentRequests,
      maxTokens: maxTokens,
      providerProfiles: providerProfiles,
      requestProviderRoutes: requestProviderRoutes,
      notify: notify,
    ),
  );

  Future<void> _configureDiscoveredAcpAgent(
    Future<AcpAgent?> Function() discover,
  ) async {
    _startupDiscoveryState = const AcpStartupDiscoveryState(
      phase: AcpStartupDiscoveryPhase.probing,
    );
    notifyListeners();
    final agent = await discover();
    if (!canAutoDiscoverAcp) {
      if (_startupDiscoveryState.phase == AcpStartupDiscoveryPhase.probing) {
        _startupDiscoveryState = const AcpStartupDiscoveryState();
        notifyListeners();
      }
      return;
    }
    if (agent != null) {
      await selectDiscoveredAcpAgent(agent);
    } else {
      _startupDiscoveryState = _startupDiscoveryState.copyWith(
        phase: AcpStartupDiscoveryPhase.notFound,
        clearCurrentAgent: true,
        dismissed: false,
      );
      notifyListeners();
    }
  }

  Future<AppSettingsSaveResult> selectDiscoveredAcpAgent(AcpAgent agent) =>
      _serializeSettingsSave(() async {
        if (!canAutoDiscoverAcp) return const AppSettingsSaveResult();
        final next = _snapshot.copyWith(
          aiConnectionMode: AiConnectionMode.acp,
          acpAgent: agent,
        );
        final result = await _persist(next);
        if (result.succeededWithoutWarnings) {
          _snapshot = next;
          _startupDiscoveryState = _startupDiscoveryState.copyWith(
            phase: AcpStartupDiscoveryPhase.configured,
            selectedAgent: agent,
            clearCurrentAgent: true,
            dismissed: false,
          );
        } else {
          final failure = feedbackForSaveResult(result);
          _feedback = failure.feedback;
          _activePersistenceIssue = failure.issue;
          _activePersistenceSummary = failure.summary;
          _activePersistenceDetail = failure.detail;
          _startupDiscoveryState = _startupDiscoveryState.copyWith(
            phase: AcpStartupDiscoveryPhase.notFound,
            clearCurrentAgent: true,
          );
        }
        notifyListeners();
        return result;
      }, manual: false);

  Future<AppSettingsSaveResult> _serializeSettingsSave(
    Future<AppSettingsSaveResult> Function() action, {
    bool manual = true,
  }) async {
    if (manual) {
      _manualSettingsChanged = true;
      if (_startupDiscoveryState.phase != AcpStartupDiscoveryPhase.idle &&
          hasConfiguredAi) {
        _startupDiscoveryState = const AcpStartupDiscoveryState();
      }
    }
    final pending = _pendingWorkspacePreferences;
    final completion = Completer<void>();
    _pendingWorkspacePreferences = completion.future;
    try {
      if (pending != null) await pending;
      final result = await action();
      if (manual &&
          hasConfiguredAi &&
          _startupDiscoveryState.phase != AcpStartupDiscoveryPhase.idle) {
        _startupDiscoveryState = const AcpStartupDiscoveryState();
        notifyListeners();
      }
      return result;
    } finally {
      if (identical(_pendingWorkspacePreferences, completion.future)) {
        _pendingWorkspacePreferences = null;
      }
      completion.complete();
    }
  }

  Future<void> _restore() async {
    final restored = await _storage.load();
    var loadIssue = _storage.lastLoadIssue;
    var loadDetail = _storage.lastLoadDetail;
    if (restored == null && loadIssue == AppSettingsPersistenceIssue.none) {
      return;
    }
    if (restored != null && !_hasLocalMutations) {
      _snapshot = AppSettingsSnapshot.fromJson(restored);
      _syncRequestPoolLimits();
      final account = _accountSessionStore;
      if (account != null &&
          restored['accountGatewayUrl'] != null &&
          runtimeAccountGatewayBaseUrl == null &&
          !const bool.hasEnvironment('NOVEL_ACCOUNT_GATEWAY_URL')) {
        try {
          await account.setGatewayBaseUrl(_snapshot.accountGatewayUrl);
        } catch (error) {
          _snapshot = _snapshot.copyWith(
            accountGatewayUrl: account.snapshot.gatewayBaseUrl,
          );
          loadIssue = AppSettingsPersistenceIssue.fileReadFailed;
          loadDetail = '无法恢复账号网关设置（${error.runtimeType}）。';
        }
      }
    }

    if (loadIssue != AppSettingsPersistenceIssue.none) {
      final loadFeedback = feedbackForLoadIssue(loadIssue, loadDetail);
      _activePersistenceIssue = loadFeedback.issue;
      _activePersistenceDetail = loadFeedback.detail;
      _activePersistenceSummary = loadFeedback.summary;
      _feedback = loadFeedback.feedback;
    } else if (!_hasLocalMutations) {
      _activePersistenceIssue = AppSettingsPersistenceIssue.none;
      _activePersistenceSummary = null;
      _activePersistenceDetail = null;
      _hasLocalMutations = false;
    }
  }

  Future<AppSettingsSaveResult> _persist([
    AppSettingsSnapshot? snapshot,
  ]) async {
    final result = await _storage.save((snapshot ?? _snapshot).toJson());
    if (result.issue == AppSettingsPersistenceIssue.none) {
      _hasLocalMutations = false;
    }
    return result;
  }
}

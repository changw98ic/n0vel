import '../../../domain/prompt_language.dart';
import '../../../features/account/domain/account_models.dart';
import '../../llm/app_llm_client.dart';
import '../../llm/acp/acp_agent.dart';

export '../../llm/acp/acp_agent.dart';

/// Default AI request concurrency when no saved value exists.
///
/// Matches [AppLlmRequestPool]'s own default so a fresh install can run two
/// independent track evaluations in parallel.
const int defaultMaxConcurrentRequests = 3;

enum AppThemePreference { light, dark, blackHole, system }

enum AiConnectionMode { byok, acp, n0velAccountFree }

enum AcpStartupDiscoveryPhase { idle, probing, configured, notFound }

class AcpStartupDiscoveryState {
  const AcpStartupDiscoveryState({
    this.phase = AcpStartupDiscoveryPhase.idle,
    this.currentAgent,
    this.checkedAgents = const <AcpAgent>[],
    this.selectedAgent,
    this.dismissed = false,
  });

  final AcpStartupDiscoveryPhase phase;
  final AcpAgent? currentAgent;
  final List<AcpAgent> checkedAgents;
  final AcpAgent? selectedAgent;
  final bool dismissed;

  bool get isVisible => phase != AcpStartupDiscoveryPhase.idle && !dismissed;

  AcpStartupDiscoveryState copyWith({
    AcpStartupDiscoveryPhase? phase,
    AcpAgent? currentAgent,
    bool clearCurrentAgent = false,
    List<AcpAgent>? checkedAgents,
    AcpAgent? selectedAgent,
    bool clearSelectedAgent = false,
    bool? dismissed,
  }) {
    return AcpStartupDiscoveryState(
      phase: phase ?? this.phase,
      currentAgent: clearCurrentAgent
          ? null
          : (currentAgent ?? this.currentAgent),
      checkedAgents: checkedAgents ?? this.checkedAgents,
      selectedAgent: clearSelectedAgent
          ? null
          : (selectedAgent ?? this.selectedAgent),
      dismissed: dismissed ?? this.dismissed,
    );
  }
}

enum AppSettingsFeedbackTone { info, success, error }

enum AppSettingsConnectionTestStatus { idle, running, success, error }

enum AppSettingsConnectionTestOutcome {
  none,
  missingApiKey,
  missingModel,
  invalidBaseUrl,
  unsupportedModel,
  timeout,
  unauthorized,
  modelNotFound,
  networkError,
  success,
}

class AppSettingsFeedback {
  const AppSettingsFeedback({
    this.title,
    this.message,
    this.tone = AppSettingsFeedbackTone.info,
  });

  final String? title;
  final String? message;
  final AppSettingsFeedbackTone tone;
}

class AppSettingsConnectionTestState {
  const AppSettingsConnectionTestState({
    required this.status,
    required this.outcome,
    this.title,
    this.message,
    this.providerName,
  });

  const AppSettingsConnectionTestState.idle()
    : status = AppSettingsConnectionTestStatus.idle,
      outcome = AppSettingsConnectionTestOutcome.none,
      title = null,
      message = null,
      providerName = null;

  final AppSettingsConnectionTestStatus status;
  final AppSettingsConnectionTestOutcome outcome;
  final String? title;
  final String? message;
  final String? providerName;
}

class AppSettingsDiagnostic {
  const AppSettingsDiagnostic({
    required this.issueCode,
    required this.title,
    required this.summary,
    this.detail,
  });

  final String issueCode;
  final String title;
  final String summary;
  final String? detail;

  String get report {
    final buffer = StringBuffer()
      ..writeln('类别：$issueCode')
      ..writeln('标题：$title')
      ..writeln()
      ..writeln(summary);
    if (detail != null && detail!.trim().isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('诊断：$detail');
    }
    return buffer.toString().trim();
  }
}

class AppLlmProviderProfile {
  const AppLlmProviderProfile({
    required this.id,
    required this.providerName,
    required this.baseUrl,
    required this.model,
    required this.apiKey,
  });

  final String id;
  final String providerName;
  final String baseUrl;
  final String model;
  final String apiKey;

  @override
  bool operator ==(Object other) =>
      other is AppLlmProviderProfile &&
      id == other.id &&
      providerName == other.providerName &&
      baseUrl == other.baseUrl &&
      model == other.model &&
      apiKey == other.apiKey;

  @override
  int get hashCode => Object.hash(id, providerName, baseUrl, model, apiKey);

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'providerName': providerName,
      'baseUrl': baseUrl,
      'model': model,
      'apiKey': apiKey,
    };
  }

  static AppLlmProviderProfile? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final json = raw.map(
      (key, value) => MapEntry(key.toString(), value as Object?),
    );
    final id = (json['id'] as String?)?.trim() ?? '';
    final providerName = (json['providerName'] as String?)?.trim() ?? '';
    final baseUrl = (json['baseUrl'] as String?)?.trim() ?? '';
    final model = (json['model'] as String?)?.trim() ?? '';
    final apiKey = (json['apiKey'] as String?) ?? '';
    if (id.isEmpty ||
        providerName.isEmpty ||
        baseUrl.isEmpty ||
        model.isEmpty) {
      return null;
    }
    return AppLlmProviderProfile(
      id: id,
      providerName: providerName,
      baseUrl: baseUrl,
      model: model,
      apiKey: apiKey,
    );
  }
}

class AppLlmRequestProviderRoute {
  const AppLlmRequestProviderRoute({
    required this.traceNamePattern,
    required this.providerProfileId,
  });

  final String traceNamePattern;
  final String providerProfileId;

  @override
  bool operator ==(Object other) =>
      other is AppLlmRequestProviderRoute &&
      traceNamePattern == other.traceNamePattern &&
      providerProfileId == other.providerProfileId;

  @override
  int get hashCode => Object.hash(traceNamePattern, providerProfileId);

  bool matches(String traceName) {
    final pattern = traceNamePattern.trim();
    if (pattern.isEmpty) {
      return false;
    }
    if (pattern.endsWith('*')) {
      return traceName.startsWith(pattern.substring(0, pattern.length - 1));
    }
    return traceName == pattern;
  }

  Map<String, Object?> toJson() {
    return {
      'traceNamePattern': traceNamePattern,
      'providerProfileId': providerProfileId,
    };
  }

  static AppLlmRequestProviderRoute? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final json = raw.map(
      (key, value) => MapEntry(key.toString(), value as Object?),
    );
    final traceNamePattern =
        (json['traceNamePattern'] as String?)?.trim() ?? '';
    final providerProfileId =
        (json['providerProfileId'] as String?)?.trim() ?? '';
    if (traceNamePattern.isEmpty || providerProfileId.isEmpty) {
      return null;
    }
    return AppLlmRequestProviderRoute(
      traceNamePattern: traceNamePattern,
      providerProfileId: providerProfileId,
    );
  }
}

class AppSettingsSnapshot {
  static const _defaultFontSize = 18.0;
  static const _defaultLineHeight = 1.75;
  static const _defaultMaxWidth = 740.0;
  static const fontSizeRange = (
    min: 14.0,
    max: 28.0,
    initial: _defaultFontSize,
  );
  static const lineHeightRange = (
    min: 1.4,
    max: 2.4,
    initial: _defaultLineHeight,
  );
  static const maxWidthRange = (
    min: 560.0,
    max: 960.0,
    initial: _defaultMaxWidth,
  );

  const AppSettingsSnapshot({
    required this.providerName,
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    AppLlmTimeoutConfig? timeout,
    int timeoutMs = 30000,
    required this.maxConcurrentRequests,
    required this.maxTokens,
    required this.hasApiKey,
    required this.themePreference,
    this.providerProfiles = const [],
    this.requestProviderRoutes = const [],
    this.promptLanguage = PromptLanguage.zh,
    this.editorFontSize = _defaultFontSize,
    this.editorLineHeight = _defaultLineHeight,
    this.editorMaxWidth = _defaultMaxWidth,
    this.defaultFocusTier = 'standard',
    this.enabledPluginIds = const <String>{},
    this.disabledPluginIds = const <String>{},
    this.aiConnectionMode = AiConnectionMode.byok,
    this.acpAgent = AcpAgent.agy,
    this.acpExecutablePath = '',
    this.acpModel = '',
    this.accountGatewayUrl = defaultAccountGatewayBaseUrl,
    this.autoChapterRatingEnabled = true,
    this.hoverCardRequiresAlt = false,
    this.onboardingCompleted = false,
  }) : _timeout = timeout,
       _timeoutMs = timeoutMs;

  final String providerName;
  final String baseUrl;
  final String model;
  final String apiKey;
  final AppLlmTimeoutConfig? _timeout;
  final int _timeoutMs;
  final int maxConcurrentRequests;
  final int maxTokens;
  final bool hasApiKey;
  final AppThemePreference themePreference;
  final List<AppLlmProviderProfile> providerProfiles;
  final List<AppLlmRequestProviderRoute> requestProviderRoutes;
  final PromptLanguage promptLanguage;
  final double editorFontSize;
  final double editorLineHeight;
  final double editorMaxWidth;
  final String defaultFocusTier;
  final Set<String> enabledPluginIds;
  final Set<String> disabledPluginIds;
  final AiConnectionMode aiConnectionMode;
  final AcpAgent acpAgent;
  final String acpExecutablePath;
  final String acpModel;
  final String accountGatewayUrl;
  final bool autoChapterRatingEnabled;
  final bool hoverCardRequiresAlt;
  final bool onboardingCompleted;

  AppLlmTimeoutConfig get timeout =>
      _timeout ?? AppLlmTimeoutConfig.uniform(_timeoutMs);

  int get timeoutMs => timeout.receiveTimeoutMs;

  Object get _scalarValues => (
    providerName,
    baseUrl,
    model,
    apiKey,
    timeout.connectTimeoutMs,
    timeout.sendTimeoutMs,
    timeout.receiveTimeoutMs,
    timeout.idleTimeoutMs,
    maxConcurrentRequests,
    maxTokens,
    hasApiKey,
    themePreference,
    promptLanguage,
    editorFontSize,
    editorLineHeight,
    editorMaxWidth,
    defaultFocusTier,
    aiConnectionMode,
    acpAgent,
    acpExecutablePath,
    acpModel,
    accountGatewayUrl,
    autoChapterRatingEnabled,
    hoverCardRequiresAlt,
    onboardingCompleted,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppSettingsSnapshot &&
          _scalarValues == other._scalarValues &&
          _listEquals(providerProfiles, other.providerProfiles) &&
          _listEquals(requestProviderRoutes, other.requestProviderRoutes) &&
          _setEquals(enabledPluginIds, other.enabledPluginIds) &&
          _setEquals(disabledPluginIds, other.disabledPluginIds);

  @override
  int get hashCode => Object.hash(
    _scalarValues,
    Object.hashAll(providerProfiles),
    Object.hashAll(requestProviderRoutes),
    Object.hashAllUnordered(enabledPluginIds),
    Object.hashAllUnordered(disabledPluginIds),
  );

  AppSettingsSnapshot copyWith({
    String? providerName,
    String? baseUrl,
    String? model,
    String? apiKey,
    AppLlmTimeoutConfig? timeout,
    int? maxConcurrentRequests,
    int? maxTokens,
    bool? hasApiKey,
    AppThemePreference? themePreference,
    List<AppLlmProviderProfile>? providerProfiles,
    List<AppLlmRequestProviderRoute>? requestProviderRoutes,
    PromptLanguage? promptLanguage,
    double? editorFontSize,
    double? editorLineHeight,
    double? editorMaxWidth,
    String? defaultFocusTier,
    Set<String>? enabledPluginIds,
    Set<String>? disabledPluginIds,
    AiConnectionMode? aiConnectionMode,
    AcpAgent? acpAgent,
    String? acpExecutablePath,
    String? acpModel,
    String? accountGatewayUrl,
    bool? autoChapterRatingEnabled,
    bool? hoverCardRequiresAlt,
    bool? onboardingCompleted,
  }) {
    return AppSettingsSnapshot(
      providerName: providerName ?? this.providerName,
      baseUrl: baseUrl ?? this.baseUrl,
      model: model ?? this.model,
      apiKey: apiKey ?? this.apiKey,
      timeout: timeout ?? this.timeout,
      maxConcurrentRequests:
          maxConcurrentRequests ?? this.maxConcurrentRequests,
      maxTokens: maxTokens ?? this.maxTokens,
      hasApiKey: hasApiKey ?? this.hasApiKey,
      themePreference: themePreference ?? this.themePreference,
      providerProfiles: providerProfiles ?? this.providerProfiles,
      requestProviderRoutes:
          requestProviderRoutes ?? this.requestProviderRoutes,
      promptLanguage: promptLanguage ?? this.promptLanguage,
      editorFontSize: editorFontSize == null
          ? this.editorFontSize
          : _clampEditorPreference(editorFontSize, fontSizeRange),
      editorLineHeight: editorLineHeight == null
          ? this.editorLineHeight
          : _clampEditorPreference(editorLineHeight, lineHeightRange),
      editorMaxWidth: editorMaxWidth == null
          ? this.editorMaxWidth
          : _clampEditorPreference(editorMaxWidth, maxWidthRange),
      defaultFocusTier: _focusTier(defaultFocusTier ?? this.defaultFocusTier),
      enabledPluginIds: enabledPluginIds == null
          ? this.enabledPluginIds
          : Set.unmodifiable(enabledPluginIds),
      disabledPluginIds: disabledPluginIds == null
          ? this.disabledPluginIds
          : Set.unmodifiable(disabledPluginIds),
      aiConnectionMode: aiConnectionMode ?? this.aiConnectionMode,
      acpAgent: acpAgent ?? this.acpAgent,
      acpExecutablePath: acpExecutablePath ?? this.acpExecutablePath,
      acpModel: acpModel ?? this.acpModel,
      accountGatewayUrl: accountGatewayUrl ?? this.accountGatewayUrl,
      autoChapterRatingEnabled:
          autoChapterRatingEnabled ?? this.autoChapterRatingEnabled,
      hoverCardRequiresAlt: hoverCardRequiresAlt ?? this.hoverCardRequiresAlt,
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
    );
  }

  AppLlmProviderProfile get primaryProviderProfile => AppLlmProviderProfile(
    id: 'primary',
    providerName: providerName,
    baseUrl: baseUrl,
    model: model,
    apiKey: apiKey,
  );

  Map<String, Object?> toJson() {
    return {
      'providerName': providerName,
      'baseUrl': baseUrl,
      'model': model,
      'apiKey': apiKey,
      ...timeout.toJson(),
      'maxConcurrentRequests': maxConcurrentRequests,
      'maxTokens': maxTokens,
      'themePreference': themePreference.name,
      'providerProfiles': [
        for (final profile in providerProfiles) profile.toJson(),
      ],
      'requestProviderRoutes': [
        for (final route in requestProviderRoutes) route.toJson(),
      ],
      'promptLanguage': promptLanguage.name,
      'editorFontSize': editorFontSize,
      'editorLineHeight': editorLineHeight,
      'editorMaxWidth': editorMaxWidth,
      'defaultFocusTier': defaultFocusTier,
      'enabledPluginIds': enabledPluginIds.toList()..sort(),
      if (disabledPluginIds.isNotEmpty)
        'disabledPluginIds': disabledPluginIds.toList()..sort(),
      'aiConnectionMode': aiConnectionMode.name,
      'acpAgent': acpAgent.name,
      'acpExecutablePath': acpExecutablePath,
      'acpModel': acpModel,
      'accountGatewayUrl': accountGatewayUrl,
      'autoChapterRatingEnabled': autoChapterRatingEnabled,
      'hoverCardRequiresAlt': hoverCardRequiresAlt,
      'onboardingCompleted': onboardingCompleted,
    };
  }

  static AppSettingsSnapshot fromJson(Map<String, Object?> json) {
    final themeName = json['themePreference'] as String?;
    final themePreference = switch (themeName) {
      'dark' => AppThemePreference.dark,
      'blackHole' => AppThemePreference.blackHole,
      'system' => AppThemePreference.system,
      _ => AppThemePreference.light,
    };

    final apiKey = (json['apiKey'] as String?) ?? '';

    final promptLanguageName = json['promptLanguage'] as String?;
    final promptLanguage = switch (promptLanguageName) {
      'en' => PromptLanguage.en,
      _ => PromptLanguage.zh,
    };
    final providerProfiles = _providerProfilesFromJson(
      json['providerProfiles'],
    );
    final requestProviderRoutes = _requestProviderRoutesFromJson(
      json['requestProviderRoutes'],
    );

    final providerName = (json['providerName'] as String?) ?? 'OpenAI 兼容服务';
    final baseUrl =
        (json['baseUrl'] as String?) ?? 'https://api.example.com/v1';
    final model = (json['model'] as String?) ?? 'gpt-4.1-mini';
    return AppSettingsSnapshot(
      providerName: providerName,
      baseUrl: baseUrl,
      model: model,
      apiKey: apiKey,
      timeout: AppLlmTimeoutConfig.fromJson(json),
      maxConcurrentRequests:
          (json['maxConcurrentRequests'] as int?) ??
          defaultMaxConcurrentRequests,
      maxTokens: AppLlmChatRequest.normalizeMaxTokens(
        (json['maxTokens'] as int?) ?? AppLlmChatRequest.unlimitedMaxTokens,
      ),
      hasApiKey: apiKey.isNotEmpty,
      themePreference: themePreference,
      providerProfiles: _profilesWithPrimary(
        providerProfiles,
        AppLlmProviderProfile(
          id: 'primary',
          providerName: providerName,
          baseUrl: baseUrl,
          model: model,
          apiKey: apiKey,
        ),
      ),
      requestProviderRoutes: requestProviderRoutes,
      promptLanguage: promptLanguage,
      editorFontSize: _clampEditorPreference(
        json['editorFontSize'],
        fontSizeRange,
      ),
      editorLineHeight: _clampEditorPreference(
        json['editorLineHeight'],
        lineHeightRange,
      ),
      editorMaxWidth: _clampEditorPreference(
        json['editorMaxWidth'],
        maxWidthRange,
      ),
      defaultFocusTier: _focusTier(json['defaultFocusTier']),
      enabledPluginIds: _pluginIdsFromJson(json['enabledPluginIds']),
      disabledPluginIds: _pluginIdsFromJson(json['disabledPluginIds']),
      aiConnectionMode: switch (json['aiConnectionMode']) {
        'agyAcp' || 'acp' => AiConnectionMode.acp,
        'n0velAccountFree' => AiConnectionMode.n0velAccountFree,
        _ => AiConnectionMode.byok,
      },
      acpAgent: json['acpAgent'] == null
          ? AcpAgent.agy
          : AcpAgent.values.byName(json['acpAgent'] as String),
      acpExecutablePath:
          ((json['acpExecutablePath'] ?? json['agyAcpExecutablePath'])
                  as String?)
              ?.trim() ??
          '',
      acpModel:
          ((json['acpModel'] ?? json['agyAcpModel']) as String?)?.trim() ?? '',
      accountGatewayUrl: switch (json['accountGatewayUrl']) {
        final String url =>
          tryNormalizeAccountGatewayBaseUrl(url) ??
              defaultAccountGatewayBaseUrl,
        _ => defaultAccountGatewayBaseUrl,
      },
      autoChapterRatingEnabled:
          (json['autoChapterRatingEnabled'] as bool?) ?? true,
      hoverCardRequiresAlt: (json['hoverCardRequiresAlt'] as bool?) ?? false,
      onboardingCompleted: (json['onboardingCompleted'] as bool?) ?? false,
    );
  }
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _setEquals<T>(Set<T> a, Set<T> b) =>
    identical(a, b) || (a.length == b.length && a.containsAll(b));

double _clampEditorPreference(
  Object? value,
  ({double min, double max, double initial}) range,
) {
  if (value is! num || !value.isFinite) return range.initial;
  return value.clamp(range.min, range.max).toDouble();
}

String _focusTier(Object? value) => value == 'deep' ? 'deep' : 'standard';

Set<String> _pluginIdsFromJson(Object? value) {
  if (value is! List) return const <String>{};
  return Set.unmodifiable(value.whereType<String>());
}

List<AppLlmProviderProfile> _providerProfilesFromJson(Object? raw) {
  if (raw is! List) {
    return const [];
  }
  return [
    for (final item in raw)
      if (AppLlmProviderProfile.fromJson(item) != null)
        AppLlmProviderProfile.fromJson(item)!,
  ];
}

List<AppLlmProviderProfile> _profilesWithPrimary(
  List<AppLlmProviderProfile> profiles,
  AppLlmProviderProfile primary,
) {
  final updated = <AppLlmProviderProfile>[];
  var inserted = false;
  for (final profile in profiles) {
    if (profile.id == primary.id) {
      if (!inserted) {
        updated.add(primary);
        inserted = true;
      }
    } else {
      updated.add(profile);
    }
  }
  if (!inserted) {
    updated.insert(0, primary);
  }
  return List<AppLlmProviderProfile>.unmodifiable(updated);
}

List<AppLlmRequestProviderRoute> _requestProviderRoutesFromJson(Object? raw) {
  if (raw is! List) {
    return const [];
  }
  return [
    for (final item in raw)
      if (AppLlmRequestProviderRoute.fromJson(item) != null)
        AppLlmRequestProviderRoute.fromJson(item)!,
  ];
}

class ResolvedRequestSettings {
  const ResolvedRequestSettings({
    required this.providerName,
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    this.providerProfileId,
  });

  final String providerName;
  final String baseUrl;
  final String model;
  final String apiKey;
  final String? providerProfileId;
}

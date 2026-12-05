import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/llm/app_llm_client.dart';
import 'package:novel_writer/app/llm/app_llm_connection_router.dart';
import 'package:novel_writer/app/logging/app_event_log.dart';
import 'package:novel_writer/app/logging/app_event_log_storage.dart';
import 'package:novel_writer/app/state/app_ai_history_store.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_version_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/account/data/account_session_store.dart';
import 'package:novel_writer/features/account/data/account_token_storage.dart';
import 'package:novel_writer/features/account/domain/account_models.dart';
import 'package:novel_writer/features/settings/presentation/settings_shell_page.dart';
import 'package:novel_writer/features/workbench/data/workbench_ai_controller.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_inline_ai_actions.dart';

import 'test_support/fake_app_llm_client.dart';
import 'test_support/app_llm_authorized_request.dart';
import 'test_support/test_registry.dart';

const _emptyModelRequest = AppLlmChatRequest(
  baseUrl: 'https://byok.example.test/v1',
  apiKey: 'test-key',
  model: '',
  messages: [AppLlmChatMessage(role: 'user', content: '润色这段文字。')],
);

void main() {
  test(
    'BYOK reconnect and manual probes stay on BYOK after a mode change',
    () async {
      var mode = AiConnectionMode.byok;
      final reconnect = Completer<AppLlmChatRequest>();
      final byok = FakeAppLlmClient(
        responder: (request) {
          if (request.messages.singleOrNull?.content == 'ping') {
            reconnect.complete(request);
            return const AppLlmChatResult.success(text: 'pong');
          }
          if (mode != AiConnectionMode.byok) {
            return const AppLlmChatResult.success(text: 'BYOK probe');
          }
          return request.model == 'fallback-model'
              ? const AppLlmChatResult.success(text: 'fallback response')
              : const AppLlmChatResult.failure(
                  failureKind: AppLlmFailureKind.network,
                );
        },
      );
      final agy = FakeAppLlmClient();
      final account = FakeAppLlmClient();
      final router = AppLlmConnectionRouter(
        byokClient: byok,
        acpClients: {AcpAgent.agy: agy},
        acpAgent: () => AcpAgent.agy,
        managedAccountClient: account,
        connectionMode: () => mode,
        acpModel: () => 'agy-model',
      );
      final store = AppSettingsStore(
        storage: InMemoryAppSettingsStorage(),
        eventLog: AppEventLog(storage: _MemoryEventLogStorage()),
        llmClient: router,
      );
      addTearDown(() async {
        await store.quiesceLlmDispatches();
        store.dispose();
      });
      await store.save(
        providerName: 'BYOK',
        baseUrl: 'https://byok.example.test/v1',
        model: 'gpt-4.1-mini',
        apiKey: 'byok-key',
      );
      await store.upsertProviderProfile(
        const AppLlmProviderProfile(
          id: 'backup',
          providerName: 'BYOK Backup',
          baseUrl: 'https://fallback.example.test/v1',
          model: 'fallback-model',
          apiKey: 'backup-key',
        ),
      );
      final result = await requestAuthorizedAiCompletionForTest(
        store,
        messages: _emptyModelRequest.messages,
      );
      expect(result.text, 'fallback response');

      mode = AiConnectionMode.n0velAccountFree;
      final ping = await reconnect.future.timeout(const Duration(seconds: 4));
      expect(ping.apiKey, 'byok-key');
      for (final nextMode in [
        AiConnectionMode.n0velAccountFree,
        AiConnectionMode.acp,
      ]) {
        mode = nextMode;
        await store.testConnection(
          baseUrl: 'https://byok.example.test/v1',
          model: 'gpt-4.1-mini',
          apiKey: 'byok-key',
        );
        expect(
          store.connectionTestState.status,
          AppSettingsConnectionTestStatus.success,
        );
      }
      expect(agy.requests, isEmpty);
      expect(account.requests, isEmpty);
    },
  );

  test('routes each selected ACP agent for both writing paths', () async {
    final clients = {
      for (final agent in AcpAgent.values) agent: _RoutedClient(agent.name),
    };
    var selected = AcpAgent.agy;
    final router = AppLlmConnectionRouter(
      byokClient: FakeAppLlmClient(),
      acpClients: clients,
      acpAgent: () => selected,
      managedAccountClient: FakeAppLlmClient(),
      connectionMode: () => AiConnectionMode.acp,
      acpModel: () => '',
    );
    for (final agent in AcpAgent.values) {
      selected = agent;
      expect((await router.chat(_emptyModelRequest)).text, agent.name);
      expect(await router.chatStream(_emptyModelRequest).toList(), [
        agent.name,
      ]);
    }
  });

  test('routes chat and stream as the current mode changes', () async {
    var mode = AiConnectionMode.byok;
    final clients = {
      for (final mode in AiConnectionMode.values)
        mode: _RoutedClient(mode.name),
    };
    final router = AppLlmConnectionRouter(
      byokClient: clients[AiConnectionMode.byok]!,
      acpClients: {AcpAgent.agy: clients[AiConnectionMode.acp]!},
      acpAgent: () => AcpAgent.agy,
      managedAccountClient: clients[AiConnectionMode.n0velAccountFree]!,
      connectionMode: () => mode,
      acpModel: () => 'agy-selected',
    );

    for (final entry in clients.entries) {
      mode = entry.key;
      expect(
        router.supportsSinglePhysicalDispatch,
        mode == AiConnectionMode.byok,
      );
      expect((await router.chat(_emptyModelRequest)).text, mode.name);
      expect(await router.chatStream(_emptyModelRequest).toList(), [mode.name]);
      final model = mode == AiConnectionMode.acp ? 'agy-selected' : '';
      expect(entry.value.requests.single.model, model);
      expect(entry.value.streamRequests.single.model, model);
    }

    mode = AiConnectionMode.acp;
    final agy = clients[mode]!;
    const explicitModel = AppLlmChatRequest(
      baseUrl: '',
      apiKey: '',
      model: 'explicit-agy-model',
      messages: [],
    );
    await router.chat(explicitModel);
    await router.chatStream(explicitModel).drain<void>();
    expect(agy.requests.last, same(explicitModel));
    expect(agy.streamRequests.last, same(explicitModel));
  });

  test(
    'registry awaits cleanup of inactive AGY and the two other clients',
    () async {
      final byok = _RoutedClient('byok');
      final agy = _RoutedClient('agy');
      final account = _RoutedClient('account');
      final router = AppLlmConnectionRouter(
        byokClient: byok,
        acpClients: {AcpAgent.agy: agy},
        acpAgent: () => AcpAgent.agy,
        managedAccountClient: account,
        connectionMode: () => AiConnectionMode.byok,
        acpModel: () => '',
      );
      final registry = ServiceRegistry()
        ..registerSingleton<AppLlmClient>(router);

      final shutdown = registry.shutdown();
      await Future.wait([
        byok.shutdownStarted.future,
        agy.shutdownStarted.future,
        account.shutdownStarted.future,
      ]);
      await expectLater(
        router.chat(_emptyModelRequest),
        throwsA(isA<AppLlmPhysicalDispatchPreflightException>()),
      );
      byok.allowShutdown.complete();
      account.allowShutdown.complete();
      await Future<void>.delayed(Duration.zero);
      expect(registry.isRegistered<AppLlmClient>(), isTrue);
      agy.allowShutdown.complete();
      await shutdown;
      expect(registry.isRegistered<AppLlmClient>(), isFalse);
    },
  );

  test('restores legacy settings and round-trips the six new preferences', () {
    final legacy = AppSettingsSnapshot.fromJson({
      'providerName': 'My Provider',
      'baseUrl': 'https://byok.example.test/v1',
      'model': 'gpt-4.1-mini',
      'apiKey': 'test-key',
    });
    expect(legacy.aiConnectionMode, AiConnectionMode.byok);
    expect(legacy.acpExecutablePath, isEmpty);
    expect(legacy.acpModel, isEmpty);
    expect(legacy.accountGatewayUrl, defaultAccountGatewayBaseUrl);
    expect(legacy.autoChapterRatingEnabled, isTrue);
    expect(legacy.hoverCardRequiresAlt, isFalse);

    final updated = legacy.copyWith(
      aiConnectionMode: AiConnectionMode.acp,
      acpExecutablePath: '/opt/bin/agy',
      acpModel: 'acp-model',
      accountGatewayUrl: 'https://gateway.example.test',
      autoChapterRatingEnabled: false,
      hoverCardRequiresAlt: true,
    );
    final restored = AppSettingsSnapshot.fromJson(updated.toJson());
    expect(restored, updated);
    expect(restored.hashCode, updated.hashCode);
    expect(restored.apiKey, legacy.apiKey);
    expect(restored.acpExecutablePath, '/opt/bin/agy');
    expect(restored.acpModel, 'acp-model');
    expect(restored.accountGatewayUrl, 'https://gateway.example.test');
    expect(restored.autoChapterRatingEnabled, isFalse);
    expect(restored.hoverCardRequiresAlt, isTrue);
  });

  test('account readiness follows stored sign-in and quota state', () async {
    final tokens = InMemoryAccountTokenStorage();
    final session = AccountSessionStore(
      storage: tokens,
      gatewayBaseUrl: defaultAccountGatewayBaseUrl,
    );
    final settings = AppSettingsStore(
      storage: InMemoryAppSettingsStorage(),
      accountSessionStore: session,
    );
    await settings.setAiConnectionMode(AiConnectionMode.n0velAccountFree);
    expect(settings.hasAnyReadyConfiguration, isFalse);
    settings.dispose();
    session.dispose();

    await tokens.save({
      'session': const AccountSessionSnapshot(
        status: AccountAuthStatus.signedIn,
        gatewayBaseUrl: defaultAccountGatewayBaseUrl,
        user: N0velUserProfile(
          id: 'test',
          email: 'writer@example.test',
          tier: 'free',
        ),
      ).toJson(),
      'tokens': const AccountAuthTokens(
        accessToken: 'test-token',
        refreshToken: 'test-refresh-token',
        expiresAtMs: 2000000000000,
      ).toJson(),
    });
    final signedIn = AccountSessionStore(
      storage: tokens,
      gatewayBaseUrl: defaultAccountGatewayBaseUrl,
    );
    final signedInSettings = AppSettingsStore(
      storage: InMemoryAppSettingsStorage(),
      accountSessionStore: signedIn,
    );
    addTearDown(signedIn.dispose);
    addTearDown(signedInSettings.dispose);
    await signedIn.ready;
    await signedInSettings.setAiConnectionMode(
      AiConnectionMode.n0velAccountFree,
    );
    expect(signedInSettings.hasReadyConfiguration, isTrue);
    await signedIn.markQuotaExhausted(null);
    expect(signedInSettings.hasAnyReadyConfiguration, isFalse);
  });

  testWidgets(
    'inline review protects the original draft before applying the selected AGY edit',
    (tester) async {
      const original = '前文旧稿后文';
      const revised = '改写';
      final byok = _RoutedClient('BYOK');
      final agy = _RoutedClient(revised);
      late final AppSettingsStore settings;
      final router = AppLlmConnectionRouter(
        byokClient: byok,
        acpClients: {AcpAgent.agy: agy},
        acpAgent: () => AcpAgent.agy,
        managedAccountClient: _RoutedClient('n0vel'),
        connectionMode: () => settings.snapshot.aiConnectionMode,
        acpModel: () => settings.snapshot.acpModel,
      );
      final logStorage = _MemoryEventLogStorage();
      final registry = createTestRegistry(llmClient: router)
        ..registerFactory<AppEventLog>((_) => AppEventLog(storage: logStorage));
      addTearDown(registry.disposeAll);
      settings = registry.resolve<AppSettingsStore>();
      await settings.setAiConnectionMode(AiConnectionMode.acp);
      await settings.updateAcpSettings(model: 'agy-selected');
      await settings.save(
        providerName: 'BYOK',
        baseUrl: 'https://byok.example.test/v1',
        model: 'gpt-4.1-mini',
        apiKey: 'byok-key',
      );
      await settings.upsertProviderProfile(
        const AppLlmProviderProfile(
          id: 'backup',
          providerName: 'BYOK Backup',
          baseUrl: 'https://fallback.example.test/v1',
          model: 'gpt-4.1-mini',
          apiKey: 'backup-key',
        ),
      );

      final draft = registry.resolve<AppDraftStore>();
      final versions = registry.resolve<AppVersionStore>();
      final history = registry.resolve<AppAiHistoryStore>();
      final ai = WorkbenchAiController(
        settingsStore: settings,
        workspaceStore: registry.resolve<AppWorkspaceStore>(),
        eventLog: registry.resolve<AppEventLog>(),
      );
      await draft.updateTextAndPersist(original);
      String? draftWhenProtected;
      versions.addListener(() {
        if (versions.entries.first.kind == VersionSnapshotKind.preAiBatch) {
          draftWhenProtected = draft.snapshot.text;
        }
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return TextButton(
                  onPressed: () => runInlineSelectionAiAction(
                    context: context,
                    preset: InlineAiPreset.polish,
                    selection: const TextSelection(
                      baseOffset: 2,
                      extentOffset: 4,
                    ),
                    metadata: const AiRequestMetadata(
                      providerSummary: 'AGY ACP',
                      endpointLabel: '',
                      styleSummary: '',
                      sceneSummary: '',
                      characterSummary: '',
                      worldSummary: '',
                    ),
                    draftStore: draft,
                    versionStore: versions,
                    historyStore: history,
                    aiController: ai,
                    onAccepted: () {},
                  ),
                  child: const Text('开始行内 AI'),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('开始行内 AI'));
      await tester.pumpAndSettle();
      expect(find.text('接受变更'), findsOneWidget);
      expect(agy.requests.single.model, 'agy-selected');
      expect(agy.requests.single.apiKey, isEmpty);
      expect(byok.requests, isEmpty);
      expect(
        logStorage.entries.map((entry) => entry.action),
        contains('ui.ai.review_opened.succeeded'),
      );
      expect(
        settings.storyGenerationModelRouteIdentity(traceName: 'workbench'),
        containsPair('failover', isEmpty),
      );
      expect(versions.entries, isEmpty);
      await tester.tap(find.text('拒绝变更'));
      await tester.pumpAndSettle();
      expect(versions.entries, isEmpty);
      expect(draft.snapshot.text, original);

      await tester.tap(find.text('开始行内 AI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('接受变更'));
      await tester.pumpAndSettle();
      expect(draftWhenProtected, original);
      expect(draft.snapshot.text, '前文改写后文');
      expect(
        versions.entries
            .singleWhere(
              (entry) => entry.kind == VersionSnapshotKind.preAiBatch,
            )
            .content,
        original,
      );
    },
  );

  for (final (name, theme) in [
    ('light', AppTheme.light()),
    ('dark', AppTheme.dark()),
  ]) {
    testWidgets(
      'settings switches the visible connection form in $name theme',
      (tester) async {
        final registry = createTestRegistry();
        addTearDown(registry.disposeAll);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [serviceRegistryProvider.overrideWithValue(registry)],
            child: MaterialApp(theme: theme, home: const SettingsShellPage()),
          ),
        );
        await tester.pumpAndSettle();

        final byok = find.text('自有密钥');
        final agy = find.text('本地 AI 工具');
        final account = find.text('n0vel 免费账号');
        expect(byok, findsOneWidget);
        expect(agy, findsOneWidget);
        expect(account, findsOneWidget);
        expect(find.byKey(SettingsShellPage.baseUrlFieldKey), findsOneWidget);

        await tester.tap(agy);
        await tester.pumpAndSettle();
        expect(find.text('检测连接与模型'), findsOneWidget);
        expect(find.text('AGY 模型'), findsOneWidget);
        expect(find.byKey(SettingsShellPage.baseUrlFieldKey), findsNothing);

        await tester.tap(account);
        await tester.pumpAndSettle();
        expect(find.text('未登录'), findsOneWidget);
        await tester.tap(find.text('登录或注册'));
        await tester.pumpAndSettle();
        expect(find.text('n0vel 账号'), findsOneWidget);
        await tester.tap(find.text('关闭'));
        await tester.pumpAndSettle();

        await tester.tap(byok);
        await tester.pumpAndSettle();
        expect(find.byKey(SettingsShellPage.baseUrlFieldKey), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  }
}

class _RoutedClient extends FakeAppLlmClient
    implements
        AppLlmSinglePhysicalDispatchCapability,
        AppLlmPhysicalDispatchLifecycle {
  _RoutedClient(String name)
    : super(
        responder: (_) => AppLlmChatResult.success(text: name, latencyMs: 1),
        streamResponder: (_) => Stream.value(name),
      );

  final shutdownStarted = Completer<void>();
  final allowShutdown = Completer<void>();

  @override
  bool get supportsSinglePhysicalDispatch => true;

  @override
  Future<void> shutdownPhysicalDispatches() {
    shutdownStarted.complete();
    return allowShutdown.future;
  }
}

class _MemoryEventLogStorage implements AppEventLogStorage {
  final entries = <AppEventLogEntry>[];

  @override
  Future<void> write(AppEventLogEntry entry) async => entries.add(entry);
}

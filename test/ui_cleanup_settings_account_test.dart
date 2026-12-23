import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/llm/app_llm_client.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/app_dialog.dart';
import 'package:novel_writer/app/widgets/app_loading_state.dart';
import 'package:novel_writer/app/widgets/desktop_shell.dart';
import 'package:novel_writer/features/account/data/account_auth_service.dart';
import 'package:novel_writer/features/account/data/account_session_store.dart';
import 'package:novel_writer/features/account/data/account_token_storage.dart';
import 'package:novel_writer/features/account/domain/account_models.dart';
import 'package:novel_writer/features/account/presentation/account_auth_sheet.dart';
import 'package:novel_writer/features/settings/presentation/settings_dialogs.dart';
import 'package:novel_writer/features/settings/presentation/settings_shell_components.dart';
import 'package:novel_writer/features/settings/presentation/settings_shell_page.dart';

import 'test_support/fake_app_llm_client.dart';
import 'test_support/test_registry.dart';

const _profile = AppLlmProviderProfile(
  id: 'backup',
  providerName: '备用服务',
  baseUrl: 'https://backup.example.test/v1',
  model: 'gpt-4.1-mini',
  apiKey: 'backup-key',
);

void main() {
  group('showAppConfirmDialog', () {
    for (final (name, themeBuilder) in [
      ('light', AppTheme.light),
      ('dark', AppTheme.dark),
      ('blackHole', AppTheme.blackHole),
    ]) {
      testWidgets('destructive confirm uses danger colors in $name theme', (
        tester,
      ) async {
        bool? result;
        await tester.pumpWidget(
          MaterialApp(
            theme: themeBuilder(),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    result = await showAppConfirmDialog(
                      context: context,
                      title: '删除服务',
                      description: '删除后无法恢复。',
                      confirmText: '删除',
                      isDestructive: true,
                    );
                  },
                  child: const Text('打开确认框'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开确认框'));
        await tester.pumpAndSettle();

        final palette = desktopPalette(tester.element(find.byType(Dialog)));
        final confirm = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, '删除'),
        );
        final background = confirm.style!.backgroundColor!.resolve({});
        final foreground = confirm.style!.foregroundColor!.resolve({});
        expect(background, palette.danger);
        expect(foreground, palette.foregroundInverse);
        expect(_contrast(foreground!, background!), greaterThanOrEqualTo(4.5));

        await tester.tap(find.widgetWithText(OutlinedButton, '取消'));
        await tester.pumpAndSettle();
        expect(result, isFalse);
      });
    }

    testWidgets(
      'non-destructive confirm keeps the primary style and returns true',
      (tester) async {
        bool? result;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    result = await showAppConfirmDialog(
                      context: context,
                      title: '保存修改',
                      confirmText: '确定',
                    );
                  },
                  child: const Text('打开确认框'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开确认框'));
        await tester.pumpAndSettle();

        final palette = desktopPalette(tester.element(find.byType(Dialog)));
        final confirm = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, '确定'),
        );
        expect(confirm.style?.backgroundColor, isNull);
        expect(palette.buttonPrimaryFill, isNot(equals(palette.danger)));

        await tester.tap(find.widgetWithText(FilledButton, '确定'));
        await tester.pumpAndSettle();
        expect(result, isTrue);
      },
    );
  });

  group('settings components', () {
    testWidgets(
      'SettingsChoiceButton selected state stays low emphasis and tappable',
      (tester) async {
        var taps = 0;
        const selectedKey = ValueKey('choice-selected');
        const unselectedKey = ValueKey('choice-unselected');
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Column(
                children: [
                  SettingsChoiceButton(
                    buttonKey: selectedKey,
                    label: '选中项',
                    selected: true,
                    onTap: () => taps++,
                  ),
                  SettingsChoiceButton(
                    buttonKey: unselectedKey,
                    label: '未选项',
                    selected: false,
                    onTap: () => taps++,
                  ),
                ],
              ),
            ),
          ),
        );

        expect(find.byType(FilledButton), findsNothing);
        final selected = tester.widget<OutlinedButton>(find.byKey(selectedKey));
        final unselected = tester.widget<OutlinedButton>(
          find.byKey(unselectedKey),
        );
        final selectedBackground = selected.style!.backgroundColor!.resolve({
          WidgetState.selected,
        });
        final unselectedBackground = unselected.style!.backgroundColor!.resolve(
          {},
        );
        expect(selectedBackground, isNot(unselectedBackground));
        expect(
          find.descendant(
            of: find.byKey(selectedKey),
            matching: find.byIcon(Icons.check),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(unselectedKey),
            matching: find.byIcon(Icons.check),
          ),
          findsNothing,
        );

        await tester.tap(find.byKey(selectedKey));
        await tester.pump();
        expect(taps, 1);
      },
    );

    testWidgets(
      'SettingsProfileCard marks the default profile and offers unchecked radio for others',
      (tester) async {
        var setPrimaryCalls = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Column(
                children: [
                  SettingsProfileCard(
                    profile: const AppLlmProviderProfile(
                      id: 'primary',
                      providerName: '默认服务',
                      baseUrl: 'https://primary.example.test/v1',
                      model: 'gpt-4.1-mini',
                      apiKey: 'key',
                    ),
                    isPrimary: true,
                    onEdit: () {},
                    onDelete: () {},
                    onTest: () {},
                    onSetPrimary: null,
                  ),
                  SettingsProfileCard(
                    profile: _profile,
                    onEdit: () {},
                    onDelete: () {},
                    onTest: () {},
                    onSetPrimary: () => setPrimaryCalls++,
                  ),
                ],
              ),
            ),
          ),
        );

        expect(find.text('默认'), findsOneWidget);
        expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
        expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
        expect(find.byTooltip('设为默认'), findsOneWidget);

        await tester.tap(find.byTooltip('设为默认'));
        await tester.pump();
        expect(setPrimaryCalls, 1);
      },
    );

    testWidgets('route labels use 正文写作 and do not expose snake_case keys', (
      tester,
    ) async {
      expect(tracePatternLabel('scene_prose_generation'), '正文写作');
      expect(
        kRoutePatternOptions.map((option) => option.$2),
        isNot(contains('散文生成')),
      );
      expect(
        kRoutePatternOptions.any((option) => option.$2.contains('_')),
        isFalse,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SettingsRouteCard(
              route: const AppLlmRequestProviderRoute(
                traceNamePattern: 'scene_prose_generation',
                providerProfileId: 'backup',
              ),
              profiles: const [_profile],
              onEdit: () {},
              onDelete: () {},
            ),
          ),
        ),
      );

      expect(find.text('正文写作'), findsOneWidget);
      expect(find.byTooltip('scene_prose_generation'), findsNothing);
      expect(find.textContaining('scene_prose_generation'), findsNothing);
    });

    testWidgets(
      'settings page labels the ACP dropdown and keeps one primary button per tab',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final registry = createTestRegistry();
        addTearDown(registry.disposeAll);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [serviceRegistryProvider.overrideWithValue(registry)],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const SettingsShellPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(FilledButton), findsOneWidget);

        await tester.tap(find.text('本地 AI 工具'));
        await tester.pumpAndSettle();
        expect(find.byType(DropdownButton<AcpAgent>), findsOneWidget);
        expect(find.text('AI 工具类型'), findsOneWidget);
        expect(find.byType(FilledButton), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  });

  group('settings routing connection test', () {
    Future<void> pumpRoutingPage(
      WidgetTester tester, {
      required Future<void> Function(AppSettingsStore store) seed,
      FakeAppLlmClient? llmClient,
    }) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final registry = createTestRegistry(llmClient: llmClient);
      addTearDown(registry.disposeAll);
      final store = registry.resolve<AppSettingsStore>();
      await seed(store);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [serviceRegistryProvider.overrideWithValue(registry)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const SettingsShellPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(SettingsShellPage.tabRoutingKey));
      await tester.pumpAndSettle();
    }

    testWidgets('connection test error renders on the advanced tab', (
      tester,
    ) async {
      await pumpRoutingPage(
        tester,
        seed: (store) async {
          await store.upsertProviderProfile(
            const AppLlmProviderProfile(
              id: 'bad-url',
              providerName: '无效服务',
              baseUrl: 'not-a-url',
              model: 'gpt-4.1-mini',
              apiKey: 'key',
            ),
          );
        },
      );

      expect(find.text('无效服务 · gpt-4.1-mini'), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);

      await tester.tap(find.byTooltip('测试连接'));
      await tester.pumpAndSettle();

      expect(find.text('请输入有效的接口地址'), findsWidgets);
      expect(find.text('修正接口地址后再测试连接。'), findsOneWidget);

      await tester.tap(find.byKey(SettingsShellPage.tabAiKey));
      await tester.pumpAndSettle();
      expect(find.text('修正接口地址后再测试连接。'), findsOneWidget);
    });

    testWidgets(
      'connection test shows progress, disables the button and shows success on the current tab',
      (tester) async {
        final gate = Completer<AppLlmChatResult>();
        final client = FakeAppLlmClient(responder: (_) => gate.future);
        await pumpRoutingPage(
          tester,
          llmClient: client,
          seed: (store) async {
            await store.upsertProviderProfile(
              const AppLlmProviderProfile(
                id: 'live',
                providerName: '测试服务',
                baseUrl: 'https://live.example.test/v1',
                model: 'gpt-4.1-mini',
                apiKey: 'live-key',
              ),
            );
          },
        );

        await tester.tap(find.byTooltip('测试连接'));
        await tester.pump();

        expect(find.text('正在测试连接'), findsWidgets);
        expect(find.byType(AppLoadingIndicator), findsWidgets);
        final testingButtons = tester
            .widgetList<IconButton>(find.byType(IconButton))
            .where((button) => button.tooltip == '正在测试连接')
            .toList();
        expect(testingButtons, hasLength(1));
        expect(testingButtons.single.onPressed, isNull);

        gate.complete(
          const AppLlmChatResult.success(text: 'pong', latencyMs: 42),
        );
        await tester.pumpAndSettle();
        expect(find.text('连接测试成功'), findsWidgets);
        expect(find.text('gpt-4.1-mini · 42ms'), findsOneWidget);
        expect(find.text('服务：测试服务'), findsOneWidget);
        expect(find.text('连接测试成功 · 测试服务'), findsOneWidget);
      },
    );

    testWidgets(
      'saving invalid config after successful test clears stale success and shows save error',
      (tester) async {
        final client = FakeAppLlmClient(
          responder: (_) async =>
              const AppLlmChatResult.success(text: 'pong', latencyMs: 42),
        );
        await pumpRoutingPage(
          tester,
          llmClient: client,
          seed: (store) async {
            await store.upsertProviderProfile(
              const AppLlmProviderProfile(
                id: 'primary',
                providerName: '测试服务',
                baseUrl: 'https://live.example.test/v1',
                model: 'gpt-4.1-mini',
                apiKey: 'live-key',
              ),
            );
          },
        );

        await tester.tap(find.byTooltip('测试连接'));
        await tester.pumpAndSettle();
        expect(find.text('连接测试成功'), findsWidgets);

        await tester.tap(find.byKey(SettingsShellPage.tabAiKey));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(SettingsShellPage.baseUrlFieldKey),
          'not-a-url',
        );
        await tester.pump();
        final saveButton = find.byKey(SettingsShellPage.saveButtonKey);
        await tester.ensureVisible(saveButton);
        await tester.pumpAndSettle();
        await tester.tap(saveButton);
        await tester.pumpAndSettle();

        expect(find.text('请输入有效的接口地址'), findsWidgets);
        expect(find.textContaining('连接测试成功'), findsNothing);
        expect(find.text('服务：测试服务'), findsNothing);
        expect(find.text('gpt-4.1-mini · 42ms'), findsNothing);
      },
    );
  });

  group('account auth sheet', () {
    Future<void> openAccountSheet(
      WidgetTester tester,
      AccountSessionStore store,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    showAccountAuthDialog(context, sessionStore: store),
                child: const Text('打开账号'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开账号'));
      await tester.pumpAndSettle();
    }

    testWidgets('shows 免费版 instead of raw free plan text', (tester) async {
      final storage = InMemoryAccountTokenStorage();
      const reset = '2030-01-02T00:00:00Z';
      final session = AccountSessionSnapshot(
        status: AccountAuthStatus.quotaExhausted,
        gatewayBaseUrl: defaultAccountGatewayBaseUrl,
        user: const N0velUserProfile(
          id: 'writer-1',
          email: 'writer@example.test',
          tier: 'free',
        ),
        quotaResetsAtIso: reset,
        quota: FreeQuotaSnapshot(
          plan: 'free',
          dailyLimit: 20,
          dailyUsed: 20,
          remainingTokens: 0,
          resetsAtIso: reset,
          allowedModels: const ['novel-test'],
        ),
      );
      await storage.save({
        'session': session.toJson(),
        'tokens': const AccountAuthTokens(
          accessToken: 'access.test.token',
          refreshToken: 'refresh.test.token',
          expiresAtMs: 1893542400000,
        ).toJson(),
      });
      final store = AccountSessionStore(
        gatewayBaseUrl: defaultAccountGatewayBaseUrl,
        storage: storage,
      );
      addTearDown(store.dispose);

      await openAccountSheet(tester, store);

      expect(find.text('免费版'), findsOneWidget);
      expect(find.text('free'), findsNothing);
    });

    testWidgets('verification code field and send button are aligned', (
      tester,
    ) async {
      final store = AccountSessionStore(storage: InMemoryAccountTokenStorage());
      addTearDown(store.dispose);
      await openAccountSheet(tester, store);

      final fields = find.byType(TextFormField);
      expect(fields, findsNWidgets(2));
      final codeField = fields.at(1);
      final sendButton = find.widgetWithText(OutlinedButton, '发送验证码');
      expect(sendButton, findsOneWidget);

      final fieldRect = tester.getRect(codeField);
      final buttonRect = tester.getRect(sendButton);
      expect(
        (fieldRect.center.dy - buttonRect.center.dy).abs(),
        lessThanOrEqualTo(1.0),
      );
    });

    testWidgets('send code button disables and shows progress while sending', (
      tester,
    ) async {
      final responseGate = Completer<void>();
      final dio = Dio();
      addTearDown(() => dio.close(force: true));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            await responseGate.future;
            handler.resolve(
              Response<String>(requestOptions: options, statusCode: 200),
            );
          },
        ),
      );
      final store = AccountSessionStore(
        authService: AccountAuthService(
          gatewayBaseUrl: defaultAccountGatewayBaseUrl,
          dio: dio,
        ),
        storage: InMemoryAccountTokenStorage(),
      );
      addTearDown(store.dispose);
      await openAccountSheet(tester, store);

      await tester.enterText(
        find.byType(TextFormField).first,
        'writer@example.test',
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(OutlinedButton, '发送验证码'));
      await tester.pump();

      final sendButton = find.widgetWithText(OutlinedButton, '发送验证码');
      expect(tester.widget<OutlinedButton>(sendButton).onPressed, isNull);
      expect(
        find.descendant(
          of: sendButton,
          matching: find.byType(AppLoadingIndicator),
        ),
        findsOneWidget,
      );

      responseGate.complete();
      await tester.pumpAndSettle();
      expect(find.text('60 秒后重发'), findsOneWidget);

      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
    });
  });

  testWidgets(
    'showAppTextInputDialog disposes controller and returns trimmed text',
    (tester) async {
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showAppTextInputDialog(
                    context: context,
                    title: '重命名',
                    hintText: '输入名称',
                    initialValue: '旧名字',
                  );
                },
                child: const Text('打开输入'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开输入'));
      await tester.pumpAndSettle();
      final firstField = tester.widget<TextField>(find.byType(TextField));
      final firstController = firstField.controller!;
      expect(firstController.text, '旧名字');

      await tester.tap(find.widgetWithText(OutlinedButton, '取消'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(
        () => firstController.addListener(() {}),
        throwsA(isA<FlutterError>()),
      );

      await tester.tap(find.text('打开输入'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '  新名字  ');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(result, '新名字');
    },
  );

  testWidgets(
    'profile dialog disposes text controllers and reopens with empty fields',
    (tester) async {
      final store = AppSettingsStore(storage: InMemoryAppSettingsStorage());
      addTearDown(store.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    showProfileDialog(context: context, store: store),
                child: const Text('添加模型服务'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('添加模型服务'));
      await tester.pumpAndSettle();
      final idField = find.widgetWithText(TextField, '配置标识（英文，唯一，用于区分配置）');
      final nameField = find.widgetWithText(TextField, '模型服务名称');
      expect(idField, findsOneWidget);
      expect(nameField, findsOneWidget);
      final nameController = tester.widget<TextField>(nameField).controller!;
      await tester.enterText(nameField, '临时服务');
      await tester.pump();

      await tester.tap(find.widgetWithText(OutlinedButton, '取消'));
      await tester.pumpAndSettle();

      expect(
        () => nameController.addListener(() {}),
        throwsA(isA<FlutterError>()),
      );

      await tester.tap(find.text('添加模型服务'));
      await tester.pumpAndSettle();
      final reopened = tester.widget<TextField>(
        find.widgetWithText(TextField, '模型服务名称'),
      );
      expect(reopened.controller?.text, isEmpty);
      await tester.tap(find.widgetWithText(OutlinedButton, '取消'));
      await tester.pumpAndSettle();
    },
  );
}

double _contrast(Color a, Color b) {
  double luminance(Color color) {
    double linear(double channel) => channel <= 0.04045
        ? channel / 12.92
        : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();

    return 0.2126 * linear(color.r) +
        0.7152 * linear(color.g) +
        0.0722 * linear(color.b);
  }

  final lumA = luminance(a);
  final lumB = luminance(b);
  return (math.max(lumA, lumB) + 0.05) / (math.min(lumA, lumB) + 0.05);
}

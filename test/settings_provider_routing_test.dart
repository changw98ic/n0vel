import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:novel_writer/app/llm/acp/acp_probe_manager.dart';
import 'package:novel_writer/app/llm/app_llm_model_discovery.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/widgets/desktop_shell.dart';
import 'package:novel_writer/main.dart';
import 'test_support/app_settings_fake_storages.dart';
import 'test_support/fake_crash_detector.dart';
import 'test_support/test_registry.dart';

void main() {
  setUp(() {
    NovelWriterApp.debugRegistryOverride = createTestRegistry();
  });

  tearDown(() {
    NovelWriterApp.debugRegistryOverride = null;
  });

  Future<void> pumpSettingsPage(
    WidgetTester tester, {
    bool withBackRoute = false,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    await tester.pumpWidget(
      NovelWriterApp(
        crashDetector: FakeCrashDetector(),
        home: withBackRoute
            ? Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => const SettingsShellPage(),
                      ),
                    ),
                    child: const Text('打开设置'),
                  ),
                ),
              )
            : const SettingsShellPage(),
      ),
    );
    await tester.pump();
    if (withBackRoute) {
      await tester.tap(find.text('打开设置'));
      await tester.pumpAndSettle();
    }
  }

  /// Scroll the first ListView (provider panel) down by [delta] pixels.
  Future<void> scrollProviderPanel(WidgetTester tester, double delta) async {
    final listViews = find.byType(ListView);
    if (listViews.evaluate().isNotEmpty) {
      await tester.drag(listViews.first, Offset(0, -delta));
      await tester.pump();
    }
  }

  /// Find the FilledButton containing "保存" text (used in dialogs).
  Finder dialogSaveButton() => find.widgetWithText(FilledButton, '保存');

  /// Find the OutlinedButton containing "取消" text (used in dialogs).
  Finder dialogCancelButton() => find.widgetWithText(OutlinedButton, '取消');

  Future<void> tapVisibleKey(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  Future<void> openRoutingTab(WidgetTester tester) async {
    await tester.tap(find.byKey(SettingsShellPage.tabRoutingKey));
    await tester.pumpAndSettle();
  }

  /// Open the add-provider dialog, fill fields, and save.
  Future<void> addProviderProfile(
    WidgetTester tester, {
    required String id,
    required String name,
    required String url,
    required String model,
    required String key,
  }) async {
    await openRoutingTab(tester);
    await tapVisibleKey(tester, SettingsShellPage.addProfileButtonKey);

    await tester.enterText(find.widgetWithText(TextField, '标识（英文，唯一）'), id);
    await tester.enterText(find.widgetWithText(TextField, '模型服务名称'), name);
    await tester.enterText(find.widgetWithText(TextField, '接口地址'), url);
    await tester.enterText(find.widgetWithText(TextField, '模型'), model);
    await tester.enterText(find.widgetWithText(TextField, '密钥'), key);
    await tester.pump();

    await tester.tap(dialogSaveButton());
    await tester.pumpAndSettle();
  }

  group('AI connection modes', () {
    const desktop = TargetPlatformVariant({TargetPlatform.macOS});

    for (final mode in [
      AiConnectionMode.acp,
      AiConnectionMode.n0velAccountFree,
    ]) {
      testWidgets('${mode.name} shows and retries a persistence error', (
        tester,
      ) async {
        final store = AppSettingsStore(
          storage: _RecoveringConnectionStorage(mode),
        );
        NovelWriterApp.debugRegistryOverride!.registerSingleton(store);
        await pumpSettingsPage(tester);
        await tester.pumpAndSettle();

        expect(store.hasPersistenceIssue, isTrue);
        expect(find.textContaining('无法读取本地配置文件'), findsWidgets);
        expect(
          find.byKey(SettingsShellPage.copyDiagnosticButtonKey),
          findsOneWidget,
        );
        expect(find.byKey(SettingsShellPage.saveButtonKey), findsNothing);

        await tapVisibleKey(
          tester,
          SettingsShellPage.retrySecureStoreButtonKey,
        );

        expect(store.hasPersistenceIssue, isFalse);
        expect(store.snapshot.aiConnectionMode, mode);
        expect(find.text('本地配置文件已重新读取，当前配置已同步。'), findsOneWidget);
      });
    }

    testWidgets('settings can close while an AGY recovery is pending', (
      tester,
    ) async {
      final retry = Completer<void>();
      final store = AppSettingsStore(
        storage: _RecoveringConnectionStorage(
          AiConnectionMode.acp,
          retryGate: retry.future,
        ),
      );
      NovelWriterApp.debugRegistryOverride!.registerSingleton(store);
      await pumpSettingsPage(tester, withBackRoute: true);
      await tapVisibleKey(tester, SettingsShellPage.retrySecureStoreButtonKey);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsShellPage), findsNothing);
      retry.complete();
      await tester.pumpAndSettle();

      expect(store.snapshot.apiKey, 'sk-recovered-key');
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Back checks AGY edits and ignores hidden drafts in free mode',
      (tester) async {
        await pumpSettingsPage(tester, withBackRoute: true);
        await tester.enterText(
          find.byKey(SettingsShellPage.modelFieldKey),
          'gpt-5.4',
        );
        await tester.tap(find.text('本地 AI 工具'));
        await tester.pumpAndSettle();

        final path = find.widgetWithText(TextField, '留空时自动查找 agy');
        final model = find.widgetWithText(TextField, '留空时使用 AGY 默认模型');
        for (final (field, value) in [
          (path, '/usr/local/bin/agy'),
          (model, 'agy-model'),
        ]) {
          await tester.enterText(field, value);
          await tester.pump();
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          expect(find.text('未保存的修改'), findsOneWidget);
          await tester.tap(find.text('继续编辑'));
          await tester.pumpAndSettle();
          await tester.enterText(field, '');
        }

        await tester.enterText(model, 'agy-model');
        await tester.tap(find.text('n0vel 免费账号'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        expect(find.byType(SettingsShellPage), findsNothing);
        expect(find.text('未保存的修改'), findsNothing);
      },
      variant: desktop,
    );

    testWidgets('selecting OpenCode saves its own command and model', (
      tester,
    ) async {
      final store = AppSettingsStore(storage: InMemoryAppSettingsStorage());
      NovelWriterApp.debugRegistryOverride!.registerSingleton(store);
      await store.updateAcpSettings(
        executablePath: '/opt/agy',
        model: 'agy-model',
      );
      await pumpSettingsPage(tester);
      await tester.tap(find.text('本地 AI 工具'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButton<AcpAgent>));
      await tester.pumpAndSettle();
      for (final agent in AcpAgent.values) {
        expect(find.text(agent.label), findsWidgets);
      }
      await tester.tap(find.text('OpenCode').last);
      await tester.pumpAndSettle();
      final model = find.widgetWithText(TextField, '留空时使用 OpenCode 默认模型');
      expect(tester.widget<TextField>(model).controller!.text, isEmpty);
      await tester.enterText(model, 'provider/model');
      await tester.ensureVisible(find.text('保存本地工具设置'));
      await tester.tap(find.text('保存本地工具设置'));
      await tester.pumpAndSettle();
      expect(store.snapshot.acpAgent, AcpAgent.openCode);
      expect(store.snapshot.acpExecutablePath, isEmpty);
      expect(store.snapshot.acpModel, 'provider/model');
    }, variant: desktop);

    testWidgets(
      'AGY offers detected models and confirms copying the login command',
      (tester) async {
        final fixture = Directory.systemTemp.createTempSync(
          'settings-agy-test-',
        );
        addTearDown(() => fixture.delete(recursive: true));
        final script = File('${fixture.path}/agent.dart')
          ..writeAsStringSync(_loggedOutAgy);
        final executable = File(Platform.resolvedExecutable);
        final dartName = Platform.isWindows ? 'dart.exe' : 'dart';
        final dart = executable.uri.pathSegments.last == dartName
            ? executable.path
            : File.fromUri(
                executable.uri.resolve('../../../dart-sdk/bin/$dartName'),
              ).path;
        final launcher =
            File('${fixture.path}/fake-agy${Platform.isWindows ? '.cmd' : ''}')
              ..writeAsStringSync(
                Platform.isWindows
                    ? '@echo off\r\n"$dart" "${script.path}"\r\n'
                    : '#!/bin/sh\nexec "$dart" "${script.path}"\n',
              );
        if (!Platform.isWindows) {
          expect(Process.runSync('chmod', ['+x', launcher.path]).exitCode, 0);
        }
        String? clipboard;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboard = (call.arguments as Map)['text'] as String;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );

        await pumpSettingsPage(tester);
        await tester.tap(find.text('本地 AI 工具'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, '留空时自动查找 agy'),
          launcher.path,
        );
        await tester.runAsync(() async {
          await tester.tap(find.text('检测连接与模型'));
          await tester.pump();
          final probe = tester.widget<FutureBuilder<AcpProbeResult>>(
            find.byType(FutureBuilder<AcpProbeResult>),
          );
          await probe.future;
        });
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('选择已检测到的模型'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('agy-model'));
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(PopupMenuButton<String>, 'agy-model'),
          findsOneWidget,
        );

        await tester.tap(find.text('复制 agy acp --login'));
        await tester.pumpAndSettle();

        expect(clipboard, 'agy acp --login');
        expect(
          find.widgetWithText(SnackBar, '已复制登录命令：agy acp --login'),
          findsOneWidget,
        );
      },
      variant: desktop,
    );
  });

  group('model discovery and tabs', () {
    tearDown(() {
      debugAppLlmModelDiscovererOverride = null;
    });

    testWidgets('auto-discovers models and fills selected model on tap', (
      tester,
    ) async {
      debugAppLlmModelDiscovererOverride =
          ({
            required String baseUrl,
            String apiKey = '',
            Duration timeout = const Duration(seconds: 10),
          }) async => const AppLlmModelDiscoveryResult(
            models: ['deepseek-chat', 'deepseek-reasoner'],
          );

      await pumpSettingsPage(tester);
      await tester.tap(find.byKey(SettingsShellPage.discoverModelsButtonKey));
      await tester.pumpAndSettle();

      expect(find.text('已发现 2 个可用模型，点选即可填入'), findsOneWidget);
      expect(find.text('deepseek-reasoner'), findsOneWidget);
      await tester.tap(find.text('deepseek-reasoner'));
      await tester.pumpAndSettle();

      final modelField = tester.widget<TextField>(
        find.byKey(SettingsShellPage.modelFieldKey),
      );
      expect(modelField.controller?.text, 'deepseek-reasoner');
    });

    testWidgets('saves auto-discovered nested provider model IDs', (
      tester,
    ) async {
      const modelId = 'remote-magpie/opencode-go/gemini-4-argon';
      final storage = InMemoryAppSettingsStorage();
      final store = AppSettingsStore(storage: storage);
      NovelWriterApp.debugRegistryOverride!.registerSingleton(store);
      addTearDown(store.dispose);
      debugAppLlmModelDiscovererOverride =
          ({
            required String baseUrl,
            String apiKey = '',
            Duration timeout = const Duration(seconds: 10),
          }) async => const AppLlmModelDiscoveryResult(models: [modelId]);

      await pumpSettingsPage(tester);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(SettingsShellPage.baseUrlFieldKey),
        'https://byok.example.test/v1',
      );
      await tester.enterText(
        find.byKey(SettingsShellPage.apiKeyFieldKey),
        'test-key',
      );
      await tester.tap(find.byKey(SettingsShellPage.discoverModelsButtonKey));
      await tester.pumpAndSettle();
      expect(find.text('已发现 1 个可用模型，点选即可填入'), findsOneWidget);
      await tester.tap(find.text(modelId));
      await tester.pumpAndSettle();

      final saveButton = tester.widget<FilledButton>(
        find.descendant(
          of: find.byKey(SettingsShellPage.saveButtonKey),
          matching: find.byType(FilledButton),
        ),
      );
      expect(saveButton.onPressed, isNotNull);
      await tester.tap(find.byKey(SettingsShellPage.saveButtonKey));
      await tester.pumpAndSettle();

      expect((await storage.load())!['model'], modelId);
      expect(store.snapshot.model, modelId);
    });

    testWidgets('switches cleanly between all four settings tabs', (
      tester,
    ) async {
      await pumpSettingsPage(tester);
      expect(find.text('AI 连接方式'), findsOneWidget);

      await tester.tap(find.byKey(SettingsShellPage.tabAppearanceKey));
      await tester.pumpAndSettle();
      expect(find.text('外观（即时生效）'), findsOneWidget);
      expect(find.text('写作画布排版'), findsOneWidget);

      await tester.tap(find.byKey(SettingsShellPage.tabRoutingKey));
      await tester.pumpAndSettle();
      expect(find.text('多模型服务配置'), findsOneWidget);
      expect(find.text('按场景分配模型'), findsOneWidget);

      await tester.tap(find.byKey(SettingsShellPage.tabPluginsKey));
      await tester.pumpAndSettle();
      expect(find.text('插件管理'), findsOneWidget);
    });
  });

  group('multi-provider section', () {
    testWidgets('shows empty state when no profiles exist', (tester) async {
      await pumpSettingsPage(tester);
      await openRoutingTab(tester);
      final panel = find.byKey(SettingsShellPage.providerConfigKey);
      expect(tester.getSize(panel).width, 920);
      expect(tester.getTopLeft(panel).dx, 44);

      expect(find.text('多模型服务配置'), findsOneWidget);
      expect(find.text('暂无额外模型服务。'), findsOneWidget);
      expect(find.byKey(SettingsShellPage.addProfileButtonKey), findsOneWidget);
    });

    testWidgets('add provider dialog creates a profile card', (tester) async {
      await pumpSettingsPage(tester);

      await addProviderProfile(
        tester,
        id: 'glm-review',
        name: '智谱 GLM',
        url: 'https://open.bigmodel.cn/api/paas/v4',
        model: 'glm-5.1',
        key: 'test-key',
      );

      expect(find.text('智谱 GLM · glm-5.1'), findsOneWidget);
      expect(find.text('暂无额外模型服务。'), findsNothing);
    });

    testWidgets('provider catalog adds a provider without manual fields', (
      tester,
    ) async {
      await pumpSettingsPage(tester);
      await openRoutingTab(tester);
      await tester.ensureVisible(
        find.byKey(SettingsShellPage.providerCatalogButtonKey),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(SettingsShellPage.providerCatalogButtonKey));
      await tester.pumpAndSettle();

      expect(find.text('DeepSeek · deepseek-chat'), findsOneWidget);
      await tester.tap(find.text('添加').first);
      await tester.pumpAndSettle();

      expect(find.text('智谱 GLM 中国按量 API · glm-5.1'), findsOneWidget);
      expect(find.text('https://open.bigmodel.cn/api/paas/v4'), findsOneWidget);
    });

    testWidgets('provider catalog lists common Chinese service templates', (
      tester,
    ) async {
      await pumpSettingsPage(tester);
      await openRoutingTab(tester);
      await tester.ensureVisible(
        find.byKey(SettingsShellPage.providerCatalogButtonKey),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(SettingsShellPage.providerCatalogButtonKey));
      await tester.pumpAndSettle();

      expect(find.text('智谱 GLM 中国按量 API · glm-5.1'), findsOneWidget);
      expect(find.text('Z.AI GLM 国际按量 API · glm-5.1'), findsOneWidget);
      expect(find.text('智谱 GLM Coding Plan 中国 · glm-4.7'), findsOneWidget);
      expect(find.text('Z.AI GLM Coding Plan 国际 · glm-4.7'), findsOneWidget);
      expect(
        find.text('Kimi Code 会员 Coding API · kimi-for-coding'),
        findsOneWidget,
      );
      expect(find.text('阿里百炼 中国按量 API · qwen-plus'), findsOneWidget);
      expect(find.text('阿里百炼 国际按量 API · qwen-plus'), findsOneWidget);
      expect(find.text('阿里百炼 美国按量 API · qwen-plus-us'), findsOneWidget);
      expect(
        find.text('阿里百炼 Coding Plan 中国 · qwen3-coder-plus'),
        findsOneWidget,
      );
      expect(find.text('火山方舟 Coding Plan · ark-code-latest'), findsOneWidget);
      expect(find.text('MiniMax 国际 · MiniMax-M2.7'), findsOneWidget);
      expect(find.text('MiniMax 中国 · MiniMax-M2.7'), findsOneWidget);
      expect(
        find.text('MiniMax Coding Plan 国际 · codex-MiniMax-M2.7'),
        findsOneWidget,
      );
      expect(
        find.text('MiniMax Coding Plan 中国 · codex-MiniMax-M2.7'),
        findsOneWidget,
      );
      expect(
        find.text('腾讯 TokenHub Token Plan · hunyuan-2.0-instruct'),
        findsOneWidget,
      );
      expect(
        find.text('腾讯 TokenHub 企业版 · hunyuan-2.0-instruct'),
        findsOneWidget,
      );
      expect(find.text('美团 LongCat · LongCat-Flash-Chat'), findsOneWidget);
      expect(find.text('Xiaomi MiMo 按量 API · mimo-v2-pro'), findsOneWidget);
      expect(
        find.text('Xiaomi MiMo Token Plan CN · mimo-v2.5-pro'),
        findsOneWidget,
      );
    });

    testWidgets('add provider dialog dismisses on cancel', (tester) async {
      await pumpSettingsPage(tester);
      await openRoutingTab(tester);

      await tapVisibleKey(tester, SettingsShellPage.addProfileButtonKey);

      expect(find.byType(DesktopModalDialog), findsOneWidget);

      await tester.tap(dialogCancelButton());
      await tester.pumpAndSettle();

      expect(find.byType(DesktopModalDialog), findsNothing);
      expect(find.text('暂无额外模型服务。'), findsOneWidget);
    });
  });

  group('route rules section', () {
    testWidgets('shows empty state when no routes exist', (tester) async {
      await pumpSettingsPage(tester);
      await openRoutingTab(tester);

      expect(find.text('按场景分配模型'), findsOneWidget);
      expect(find.text('暂未单独分配，全部使用默认模型。'), findsOneWidget);
      expect(find.byKey(SettingsShellPage.addRouteButtonKey), findsOneWidget);
    });

    testWidgets('add route dialog is blocked when no profiles exist', (
      tester,
    ) async {
      await pumpSettingsPage(tester);
      await openRoutingTab(tester);

      await tapVisibleKey(tester, SettingsShellPage.addRouteButtonKey);

      // No dialog should appear.
      expect(find.byType(DesktopModalDialog), findsNothing);
    });

    testWidgets('add route dialog creates a route card after profile exists', (
      tester,
    ) async {
      await pumpSettingsPage(tester);

      // First, add a provider profile.
      await scrollProviderPanel(tester, 600);
      await addProviderProfile(
        tester,
        id: 'glm-review',
        name: '智谱 GLM',
        url: 'https://open.bigmodel.cn/api/paas/v4',
        model: 'glm-5.1',
        key: 'test-key',
      );

      // Scroll further to reach the route section.
      await scrollProviderPanel(tester, 400);

      // Add a route.
      await tapVisibleKey(tester, SettingsShellPage.addRouteButtonKey);

      expect(find.byType(DesktopModalDialog), findsOneWidget);

      await tester.tap(dialogSaveButton());
      await tester.pumpAndSettle();

      expect(find.byType(DesktopModalDialog), findsNothing);
      expect(find.text('暂未单独分配，全部使用默认模型。'), findsNothing);
      expect(find.text('散文生成'), findsOneWidget);
      expect(find.byTooltip('scene_prose_generation'), findsOneWidget);
      expect(find.textContaining('智谱 GLM'), findsWidgets);
    });
  });

  group('profile and route display', () {
    testWidgets('profile card shows provider name and model', (tester) async {
      await pumpSettingsPage(tester);
      await scrollProviderPanel(tester, 600);

      await addProviderProfile(
        tester,
        id: 'mimo',
        name: 'Xiaomi MiMo',
        url: 'https://token-plan-cn.xiaomimimo.com/v1',
        model: 'mimo-v2.5-pro',
        key: 'mimo-key',
      );

      // Scroll to make the new profile card visible.
      await scrollProviderPanel(tester, 200);

      expect(find.text('Xiaomi MiMo · mimo-v2.5-pro'), findsOneWidget);
    });

    testWidgets('profile card can switch the default provider', (tester) async {
      await pumpSettingsPage(tester);
      await addProviderProfile(
        tester,
        id: 'deepseek',
        name: 'DeepSeek',
        url: 'https://api.deepseek.com',
        model: 'deepseek-chat',
        key: 'deepseek-key',
      );

      await tester.tap(find.byTooltip('设为默认').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(SettingsShellPage.tabAiKey));
      await tester.pumpAndSettle();

      expect(find.text('DeepSeek'), findsWidgets);
      expect(find.text('https://api.deepseek.com'), findsWidgets);
      expect(find.text('deepseek-chat'), findsWidgets);
    });

    testWidgets('deleting a profile removes its card', (tester) async {
      await pumpSettingsPage(tester);
      await scrollProviderPanel(tester, 600);

      await addProviderProfile(
        tester,
        id: 'tmp',
        name: 'Temp',
        url: 'https://tmp.example.com/v1',
        model: 'glm-5.1',
        key: 'key',
      );

      expect(find.text('Temp · glm-5.1'), findsOneWidget);

      final deleteButtons = find.byIcon(Icons.delete_outline);
      await tester.tap(deleteButtons.first);
      await tester.pumpAndSettle();

      expect(find.text('Temp · glm-5.1'), findsNothing);
      expect(find.text('暂无额外模型服务。'), findsOneWidget);
    });
  });
}

class _RecoveringConnectionStorage extends RecoveringReadStorage {
  _RecoveringConnectionStorage(this.mode, {this.retryGate});

  final AiConnectionMode mode;
  final Future<void>? retryGate;

  @override
  Future<Map<String, Object?>?> load() async {
    final data = (await super.load())!;
    if (lastLoadIssue == AppSettingsPersistenceIssue.none) await retryGate;
    return {...data, 'aiConnectionMode': mode.name};
  }
}

const _loggedOutAgy = r'''
import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  final request = jsonDecode(stdin.readLineSync()!) as Map<String, dynamic>;
  stdout.writeln(jsonEncode({
    'jsonrpc': '2.0',
    'id': request['id'],
    'result': {
      'protocolVersion': 1,
      'authStatus': false,
      'models': ['agy-model'],
    },
  }));
  await stdout.flush();
  stdin.readLineSync();
}
''';

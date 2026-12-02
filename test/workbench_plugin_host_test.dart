import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/feature_registrations.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/plugins/n0vel_plugin.dart';
import 'package:novel_writer/app/plugins/workbench_plugin_host.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/story_generation_run_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/settings/presentation/settings_shell_page.dart';
import 'package:novel_writer/features/story_generation/plugin/multi_agent_story_studio_plugin.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_shell_page.dart';

import 'test_support/test_registry.dart';

const _pluginId = MultiAgentStoryStudioPlugin.pluginId;

void main() {
  test('legacy settings use the default workbench preferences', () {
    final settings = AppSettingsSnapshot.fromJson({'model': 'gpt-4.1-mini'});

    expect(settings.editorFontSize, 18.0);
    expect(settings.editorLineHeight, 1.75);
    expect(settings.editorMaxWidth, 740.0);
    expect(settings.editorParagraphSpacing, 12.0);
    expect(settings.defaultFocusTier, 'standard');
    expect(settings.enabledPluginIds, isEmpty);
  });

  test('workbench preferences survive copyWith and a JSON round trip', () {
    final updated = AppSettingsSnapshot.fromJson({}).copyWith(
      editorFontSize: 23,
      editorLineHeight: 1.9,
      editorMaxWidth: 800,
      editorParagraphSpacing: 16,
      defaultFocusTier: 'deep',
      enabledPluginIds: {_pluginId, 'another_plugin'},
    );
    final json =
        jsonDecode(jsonEncode(updated.toJson())) as Map<String, Object?>;
    final restored = AppSettingsSnapshot.fromJson(json);

    expect(restored.toJson(), updated.toJson());
    expect(restored, updated);
    expect(restored.hashCode, updated.hashCode);
    expect(restored.copyWith(defaultFocusTier: 'standard'), isNot(updated));
    expect(restored.editorFontSize, 23.0);
    expect(restored.editorLineHeight, 1.9);
    expect(restored.editorMaxWidth, 800.0);
    expect(restored.editorParagraphSpacing, 16.0);
    expect(restored.defaultFocusTier, 'deep');
    expect(restored.enabledPluginIds, {_pluginId, 'another_plugin'});
  });

  test(
    'typography writes preserve valid boundaries and clamp outside them',
    () async {
      final storage = InMemoryAppSettingsStorage();
      final store = AppSettingsStore(storage: storage);
      addTearDown(store.dispose);

      await store.updateEditorTypography(
        fontSize: 28,
        lineHeight: 2.4,
        maxWidth: 960,
        paragraphSpacing: 32,
      );
      await store.setDefaultFocusTier('deep');
      final saved = AppSettingsSnapshot.fromJson((await storage.load())!);
      expect(saved.editorFontSize, 28.0);
      expect(saved.editorLineHeight, 2.4);
      expect(saved.editorMaxWidth, 960.0);
      expect(saved.editorParagraphSpacing, 32.0);
      expect(saved.defaultFocusTier, 'deep');

      await store.updateEditorTypography(
        fontSize: 1,
        lineHeight: 0,
        maxWidth: 1000,
        paragraphSpacing: -1,
      );
      expect(store.snapshot.editorFontSize, 14.0);
      expect(store.snapshot.editorLineHeight, 1.4);
      expect(store.snapshot.editorMaxWidth, 960.0);
      expect(store.snapshot.editorParagraphSpacing, 0.0);
      expect(store.snapshot.defaultFocusTier, 'deep');

      final invalid = AppSettingsSnapshot.fromJson({
        'editorFontSize': 100,
        'editorLineHeight': 'invalid',
        'editorMaxWidth': 0,
        'editorParagraphSpacing': 40,
        'defaultFocusTier': 'unsupported',
      });
      expect(invalid.editorFontSize, 28.0);
      expect(invalid.editorLineHeight, 1.75);
      expect(invalid.editorMaxWidth, 560.0);
      expect(invalid.editorParagraphSpacing, 32.0);
      expect(invalid.defaultFocusTier, 'standard');
    },
  );

  test('a preference change during startup preserves saved settings', () async {
    final storage = InMemoryAppSettingsStorage();
    await storage.save({'model': 'saved-model', 'editorFontSize': 26});
    final store = AppSettingsStore(storage: storage);
    addTearDown(store.dispose);

    await store.setDefaultFocusTier('deep');

    final saved = AppSettingsSnapshot.fromJson((await storage.load())!);
    expect(saved.model, 'saved-model');
    expect(saved.editorFontSize, 26.0);
    expect(saved.defaultFocusTier, 'deep');
  });

  test(
    'default-on plugins can be disabled and register once per host',
    () async {
      final registry = ServiceRegistry();
      final storage = InMemoryAppSettingsStorage();
      final settings = AppSettingsStore(storage: storage);
      final plugin = _DefaultOnPlugin();
      final host = WorkbenchPluginHost(
        settingsStore: settings,
        registry: registry,
        plugins: [plugin],
      );
      addTearDown(host.dispose);
      addTearDown(settings.dispose);

      expect(host.isEnabled(plugin.id), isTrue);
      await host.setPluginEnabled(plugin.id, false);
      expect(host.isEnabled(plugin.id), isFalse);

      final restoredSettings = AppSettingsStore(storage: storage);
      final restoredHost = WorkbenchPluginHost(
        settingsStore: restoredSettings,
        registry: registry,
        plugins: [_DefaultOnPlugin()],
      );
      addTearDown(restoredHost.dispose);
      addTearDown(restoredSettings.dispose);
      await Future<void>.delayed(Duration.zero);
      expect(restoredHost.isEnabled(plugin.id), isFalse);

      await host.setPluginEnabled(plugin.id, true);
      expect(host.isEnabled(plugin.id), isTrue);
      expect(plugin.serviceRegistrations, 1);
      expect(plugin.routeRegistrations, 1);
    },
  );

  testWidgets('the default-off studio exposes no contributions', (
    tester,
  ) async {
    final registry = createTestRegistry();
    // The disabled plugin must not resolve the run store.
    registry.registerFactory<StoryGenerationRunStore>(
      (_) => throw StateError('The disabled plugin resolved its run store.'),
    );
    registry.registerFactory<WorkbenchPluginHost>(createWorkbenchPluginHost);
    addTearDown(registry.disposeAll);
    final host = registry.resolve<WorkbenchPluginHost>();
    addTearDown(host.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Consumer(
          builder: (context, ref, _) {
            expect(host.plugins.single.id, _pluginId);
            expect(host.isEnabled(_pluginId), isFalse);
            expect(host.enabledPlugins, isEmpty);
            expect(host.activeWorkbenchPanels(), isEmpty);
            expect(host.buildWorkbenchOverlayBanners(context, ref), isEmpty);
            expect(host.activeCommandPaletteEntries(context, ref), isEmpty);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  });

  testWidgets(
    'enables, restores a run banner, and removes all contributions on disable',
    (tester) async {
      final registry = createTestRegistry();
      final storage = InMemoryAppSettingsStorage();
      registry.registerFactory<AppSettingsStore>(
        (_) => AppSettingsStore(storage: storage),
      );
      registry.registerFactory<WorkbenchPluginHost>(createWorkbenchPluginHost);
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '插件恢复测试');
      final runStore = registry.resolve<StoryGenerationRunStore>();
      await runStore.importProjectJson({
        'projectId': workspace.currentProjectId,
        'sceneRunsByScope': {
          workspace.currentSceneScopeId: StoryGenerationRunSnapshot(
            status: StoryGenerationRunStatus.running,
            sceneId: workspace.currentScene.id,
            sceneLabel: '第 1 章',
            headline: 'AI 正在试写',
            summary: '试写被中断',
            stageSummary: '正在准备候选稿',
          ).toJson(),
        },
      });
      await runStore.waitUntilReady();

      final host = registry.resolve<WorkbenchPluginHost>();
      final settings = registry.resolve<AppSettingsStore>();
      late List<WorkbenchPluginCommand> commands;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [serviceRegistryProvider.overrideWithValue(registry)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Consumer(
              builder: (context, ref, _) {
                final host = ref.watch(workbenchPluginHostProvider);
                commands = host.activeCommandPaletteEntries(context, ref);
                return Scaffold(
                  body: Column(
                    children: host.buildWorkbenchOverlayBanners(context, ref),
                  ),
                );
              },
            ),
          ),
        ),
      );
      expect(find.byKey(WorkbenchShellPage.runRecoveryPromptKey), findsNothing);

      await host.setPluginEnabled(_pluginId, true);
      await tester.pump();
      expect(host.enabledPlugins.single.id, _pluginId);
      expect(settings.isPluginEnabled(_pluginId), isTrue);
      expect((await storage.load())!['enabledPluginIds'], [_pluginId]);
      expect(host.activeWorkbenchPanels().single.id, 'multi_agent_studio');
      expect(commands.map((command) => command.title), [
        '打开沙盒监控',
        '打开多 Agent 试写面板',
      ]);
      expect(
        find.byKey(WorkbenchShellPage.runRecoveryPromptKey),
        findsOneWidget,
      );
      expect(
        find.byKey(WorkbenchShellPage.runRecoveryRetryButtonKey),
        findsOneWidget,
      );
      expect(
        find.byKey(WorkbenchShellPage.runRecoveryDiscardButtonKey),
        findsOneWidget,
      );
      expect(find.text('检测到未完成的 AI 试写'), findsOneWidget);

      commands.last.onExecute();
      await tester.pumpAndSettle();
      expect(find.text('启动多 Agent 试写'), findsOneWidget);

      final pendingDisable = host.setPluginEnabled(_pluginId, false);
      expect(host.activeWorkbenchPanels(), isEmpty);
      await pendingDisable;
      await tester.pumpAndSettle();
      expect(settings.isPluginEnabled(_pluginId), isFalse);
      expect((await storage.load())!['enabledPluginIds'], isEmpty);
      expect(host.enabledPlugins, isEmpty);
      expect(commands, isEmpty);
      expect(find.byKey(WorkbenchShellPage.runRecoveryPromptKey), findsNothing);
      expect(find.text('启动多 Agent 试写'), findsNothing);
      expect(find.text('多 Agent 试写'), findsNothing);

      await host.setPluginEnabled(_pluginId, true);
      await tester.pump();
      await tester.tap(
        find.byKey(WorkbenchShellPage.runRecoveryDiscardButtonKey),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(WorkbenchShellPage.runRecoveryPromptKey), findsNothing);
      expect(runStore.snapshot.phase, StoryGenerationRunPhase.cancel);

      await tester.pumpWidget(const SizedBox.shrink());
      host.dispose();
    },
  );

  testWidgets('settings controls update typography, focus, and plugin state', (
    tester,
  ) async {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final settings = registry.resolve<AppSettingsStore>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [serviceRegistryProvider.overrideWithValue(registry)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const SettingsShellPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final fontSizeSlider = find.byType(Slider).first;
    await tester.ensureVisible(fontSizeSlider);
    await tester.pumpAndSettle();
    await tester.tap(fontSizeSlider);
    await tester.pumpAndSettle();
    expect(settings.snapshot.editorFontSize, 21.0);

    final deepFocus = find.text('深度专注');
    await tester.ensureVisible(deepFocus);
    await tester.pumpAndSettle();
    await tester.tap(deepFocus);
    await tester.pumpAndSettle();
    expect(settings.snapshot.defaultFocusTier, 'deep');

    final pluginToggle = find.byKey(
      const ValueKey('settings-plugin-$_pluginId'),
    );
    await tester.ensureVisible(pluginToggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(pluginToggle).value, isFalse);
    await tester.tap(pluginToggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(pluginToggle).value, isTrue);
    expect(settings.isPluginEnabled(_pluginId), isTrue);
  });
}

class _DefaultOnPlugin extends MultiAgentStoryStudioPlugin {
  int serviceRegistrations = 0;
  int routeRegistrations = 0;

  @override
  String get id => 'default_on';

  @override
  bool get defaultEnabled => true;

  @override
  void registerServices(ServiceRegistry registry) => serviceRegistrations++;

  @override
  void registerRoutes() => routeRegistrations++;
}

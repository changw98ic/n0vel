import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/story_generation_run_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/settings/presentation/settings_shell_page.dart';
import 'package:novel_writer/features/story_generation/plugin/multi_agent_story_studio_plugin.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_command_palette.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_shell_page.dart';

import 'test_support/test_registry.dart';

const _pluginId = MultiAgentStoryStudioPlugin.pluginId;

void main() {
  test('legacy settings use the default workbench preferences', () {
    final settings = AppSettingsSnapshot.fromJson({'model': 'gpt-4.1-mini'});

    expect(settings.editorFontSize, 18.0);
    expect(settings.editorLineHeight, 1.75);
    expect(settings.editorMaxWidth, 740.0);
    expect(settings.defaultFocusTier, 'standard');
    expect(settings.enabledPluginIds, isEmpty);
  });

  test('workbench preferences survive copyWith and a JSON round trip', () {
    final updated = AppSettingsSnapshot.fromJson({}).copyWith(
      editorFontSize: 23,
      editorLineHeight: 1.9,
      editorMaxWidth: 800,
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
      );
      await store.setDefaultFocusTier('deep');
      final saved = AppSettingsSnapshot.fromJson((await storage.load())!);
      expect(saved.editorFontSize, 28.0);
      expect(saved.editorLineHeight, 2.4);
      expect(saved.editorMaxWidth, 960.0);
      expect(saved.defaultFocusTier, 'deep');

      await store.updateEditorTypography(
        fontSize: 1,
        lineHeight: 0,
        maxWidth: 1000,
      );
      expect(store.snapshot.editorFontSize, 14.0);
      expect(store.snapshot.editorLineHeight, 1.4);
      expect(store.snapshot.editorMaxWidth, 960.0);
      expect(store.snapshot.defaultFocusTier, 'deep');

      final invalid = AppSettingsSnapshot.fromJson({
        'editorFontSize': 100,
        'editorLineHeight': 'invalid',
        'editorMaxWidth': 0,
        'defaultFocusTier': 'unsupported',
      });
      expect(invalid.editorFontSize, 28.0);
      expect(invalid.editorLineHeight, 1.75);
      expect(invalid.editorMaxWidth, 560.0);
      expect(invalid.defaultFocusTier, 'standard');

      final nonFinite = saved.copyWith(
        editorFontSize: double.nan,
        editorLineHeight: double.infinity,
        editorMaxWidth: double.negativeInfinity,
      );
      expect(nonFinite.editorFontSize, 18.0);
      expect(nonFinite.editorLineHeight, 1.75);
      expect(nonFinite.editorMaxWidth, 740.0);
    },
  );

  testWidgets('failed enable keeps the studio switch off', (tester) async {
    final registry = createTestRegistry();
    final storage = _RejectingPluginSettingsStorage();
    await storage.save({
      'disabledPluginIds': [_pluginId],
    });
    registry.registerFactory<AppSettingsStore>(
      (_) => AppSettingsStore(storage: storage),
    );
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
    await tester.tap(find.byKey(SettingsShellPage.tabPluginsKey));
    await tester.pumpAndSettle();

    final toggle = find.byKey(const ValueKey('settings-plugin-$_pluginId'));
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    storage.rejectWrites = true;
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    expect(find.textContaining('无法保存插件设置。'), findsOneWidget);
    expect((await storage.load())!['disabledPluginIds'], [_pluginId]);
  });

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

  testWidgets('the default-off studio never loads its run store', (
    tester,
  ) async {
    final registry = createTestRegistry();
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '试写工作室默认关闭');
    // The disabled plugin must not resolve the run store.
    registry.registerFactory<StoryGenerationRunStore>(
      (_) => throw StateError('The disabled plugin resolved its run store.'),
    );
    addTearDown(registry.disposeAll);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [serviceRegistryProvider.overrideWithValue(registry)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const WorkbenchShellPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openStudioCommands(tester);

    expect(find.byKey(WorkbenchShellPage.runRecoveryPromptKey), findsNothing);
    expect(find.text('打开沙盒监控'), findsNothing);
    expect(find.text('在右侧打开多 Agent 试写'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'restores the studio and removes its workbench entries on disable',
    (tester) async {
      final registry = createTestRegistry();
      final storage = InMemoryAppSettingsStorage();
      await storage.save({
        'enabledPluginIds': [_pluginId],
      });
      registry.registerFactory<AppSettingsStore>(
        (_) => AppSettingsStore(storage: storage),
      );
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

      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [serviceRegistryProvider.overrideWithValue(registry)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const WorkbenchShellPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final settings = registry.resolve<AppSettingsStore>();
      final recoveryBanner = find.byKey(
        WorkbenchShellPage.runRecoveryPromptKey,
      );
      final recoveryDiscard = find.byKey(
        WorkbenchShellPage.runRecoveryDiscardButtonKey,
      );
      expect(recoveryBanner, findsOneWidget);
      expect(
        find.byKey(WorkbenchShellPage.runRecoveryRetryButtonKey),
        findsOneWidget,
      );
      expect(recoveryDiscard, findsOneWidget);
      expect(find.text('检测到未完成的 AI 试写'), findsOneWidget);

      await _openStudioCommands(tester);
      expect(find.text('打开沙盒监控'), findsNothing);
      expect(find.text('在右侧打开多 Agent 试写'), findsOneWidget);
      await tester.tap(find.text('在右侧打开多 Agent 试写'));
      await tester.pumpAndSettle();
      expect(find.text('启动多 Agent 试写'), findsOneWidget);

      final disable = await settings.setPluginEnabled(_pluginId, false);
      expect(disable.succeededWithoutWarnings, isTrue);
      await tester.pumpAndSettle();
      expect((await storage.load())!['enabledPluginIds'], isEmpty);
      expect((await storage.load())!['disabledPluginIds'], [_pluginId]);
      expect(recoveryBanner, findsNothing);
      expect(find.text('启动多 Agent 试写'), findsNothing);
      expect(find.text('多 Agent 试写'), findsNothing);

      final enable = await settings.setPluginEnabled(_pluginId, true);
      expect(enable.succeededWithoutWarnings, isTrue);
      await tester.pumpAndSettle();
      expect((await storage.load())!['enabledPluginIds'], [_pluginId]);
      expect(find.text('多 Agent 试写'), findsNothing);
      await tester.tap(recoveryDiscard);
      await tester.pumpAndSettle();
      expect(recoveryBanner, findsNothing);
      expect(runStore.snapshot.phase, StoryGenerationRunPhase.cancel);

      await tester.pumpWidget(const SizedBox.shrink());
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

    await tester.tap(find.byKey(SettingsShellPage.tabAppearanceKey));
    await tester.pumpAndSettle();

    final fontSizeSlider = find.byType(Slider).first;
    await tester.ensureVisible(fontSizeSlider);
    await tester.pumpAndSettle();
    await tester.tap(fontSizeSlider);
    await tester.pumpAndSettle();
    expect(settings.snapshot.editorFontSize, 21.0);

    final deepFocus = find.text('极致专注');
    await tester.ensureVisible(deepFocus);
    await tester.pumpAndSettle();
    await tester.tap(deepFocus);
    await tester.pumpAndSettle();
    expect(settings.snapshot.defaultFocusTier, 'deep');

    await tester.tap(find.byKey(SettingsShellPage.tabPluginsKey));
    await tester.pumpAndSettle();

    final pluginToggle = find.byKey(
      const ValueKey('settings-plugin-$_pluginId'),
    );
    await tester.ensureVisible(pluginToggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(pluginToggle).value, isFalse);
    await tester.tap(pluginToggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(pluginToggle).value, isTrue);
    expect(settings.snapshot.enabledPluginIds.contains(_pluginId), isTrue);
  });
}

Future<void> _openStudioCommands(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
  final palette = find.byType(WorkbenchCommandPalette);
  expect(palette, findsOneWidget);
  await tester.enterText(
    find.descendant(of: palette, matching: find.byType(TextField)),
    '插件',
  );
  await tester.pumpAndSettle();
}

class _RejectingPluginSettingsStorage extends InMemoryAppSettingsStorage {
  bool rejectWrites = false;

  @override
  Future<AppSettingsSaveResult> save(Map<String, Object?> data) async {
    if (rejectWrites) {
      return const AppSettingsSaveResult(
        issue: AppSettingsPersistenceIssue.fileWriteFailed,
      );
    }
    return super.save(data);
  }
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/navigation/app_navigator.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/desktop_shell.dart';
import 'package:novel_writer/features/characters/presentation/character_library_page.dart';
import 'package:novel_writer/features/style/presentation/reference_materials_page.dart';
import 'package:novel_writer/features/work_settings/presentation/work_settings_hub_components.dart';
import 'package:novel_writer/features/work_settings/presentation/work_settings_hub_page.dart';
import 'package:novel_writer/features/worldbuilding/presentation/worldbuilding_page.dart';

import 'test_support/test_registry.dart';

const _hubComponentsPath =
    'lib/features/work_settings/presentation/work_settings_hub_components.dart';
const _hubPagePath =
    'lib/features/work_settings/presentation/work_settings_hub_page.dart';
const _stylePagePath =
    'lib/features/style/presentation/reference_materials_page.dart';
const _desktopThemePath = 'lib/app/widgets/desktop_theme.dart';

class _StubTargetPage extends StatelessWidget {
  const _StubTargetPage(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('目标页')),
      body: Center(child: Text(label)),
    );
  }
}

class _LauncherPage extends StatelessWidget {
  const _LauncherPage({required this.page, required this.buttonLabel});

  final Widget page;
  final String buttonLabel;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => page)),
          child: Text(buttonLabel),
        ),
      ),
    );
  }
}

void _useDesktopSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void _registerRoutes() {
  AppNavigator.register(
    AppRoutes.workbench,
    (context, _) => const _StubTargetPage('工作台目标页'),
  );
  AppNavigator.register(
    AppRoutes.characters,
    (context, _) => const _StubTargetPage('人物库目标页'),
  );
  AppNavigator.register(
    AppRoutes.worldbuilding,
    (context, _) => const _StubTargetPage('世界观目标页'),
  );
  AppNavigator.register(
    AppRoutes.scenes,
    (context, _) => const _StubTargetPage('大纲规划目标页'),
  );
  AppNavigator.register(
    AppRoutes.style,
    (context, _) => const _StubTargetPage('文风设置目标页'),
  );
  AppNavigator.register(
    AppRoutes.importExport,
    (context, _) => const _StubTargetPage('导出与备份目标页'),
  );
  AppNavigator.register(
    AppRoutes.workSettingsHub,
    (context, _) => const _StubTargetPage('作品资料总览目标页'),
  );
}

Future<ServiceRegistry> _pumpPage(
  WidgetTester tester,
  Widget home, {
  bool withContent = false,
}) async {
  final registry = createTestRegistry();
  addTearDown(registry.disposeAll);
  final workspace = registry.resolve<AppWorkspaceStore>();
  workspace.createProject(
    projectName: '潮声账本',
    genre: '悬疑推理',
    summary: '旧港失踪案与跨海账本。',
  );
  if (withContent) {
    final character = workspace.createCharacter();
    workspace.updateCharacter(
      characterId: character.id,
      name: '林澄',
      role: '主角',
    );
    workspace.createScene('第一章 初章', chapterLabel: '第 1 章');
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [serviceRegistryProvider.overrideWithValue(registry)],
      child: MaterialApp(theme: AppTheme.light(), home: home),
    ),
  );
  await tester.pumpAndSettle();
  return registry;
}

Finder _filledButtons() =>
    find.byWidgetPredicate((widget) => widget is FilledButton);

void main() {
  group('纸面风格与死代码清理守卫', () {
    test('作品资料总览与文风设置源码不含毛玻璃、硬编码假数据和死符号', () {
      final hubComponents = File(_hubComponentsPath).readAsStringSync();
      final hubPage = File(_hubPagePath).readAsStringSync();
      final stylePage = File(_stylePagePath).readAsStringSync();

      for (final source in [hubComponents, hubPage, stylePage]) {
        expect(source, isNot(contains('glassCardDecoration')));
        expect(source, isNot(contains('BackdropFilter')));
      }

      expect(hubComponents, contains('appPanelDecoration(context)'));
      expect(hubComponents, isNot(contains('class WorkSettingsStatChip')));
      expect(hubComponents, isNot(contains('class WorkSettingsNavItem')));
      expect(hubComponents, isNot(contains('0xFFB6813B')));
      expect(hubComponents, isNot(contains('0xFF77736A')));

      expect(hubPage, contains('appPanelDecoration(context)'));
      expect(hubPage, isNot(contains('_WorkSettingsSummary')));
      expect(hubPage, isNot(contains('11 个角色原型')));
      expect(hubPage, isNot(contains('东方含蓄文青风')));
      expect(hubPage, isNot(contains('章节大纲')));
      expect(hubPage, isNot(contains('继续写作')));
      expect(hubPage, isNot(contains('进入编辑')));
      expect(hubPage, isNot(contains('进入写作')));
    });

    test('两个页面使用统一顶部标签，离开确认次数与处理分支一致', () {
      final hubSource = File(_hubPagePath).readAsStringSync();
      final styleSource = File(_stylePagePath).readAsStringSync();
      expect(
        'AppNavTabs.confirmIfBlocked(context)'.allMatches(hubSource).length,
        2,
      );
      expect(
        'AppNavTabs.confirmIfBlocked(context)'.allMatches(styleSource).length,
        1,
      );
    });

    test('作品资料总览与文风页不再使用底部状态栏，旧毛玻璃辅助函数已移除', () {
      final hubComponents = File(_hubComponentsPath).readAsStringSync();
      final hubPage = File(_hubPagePath).readAsStringSync();
      final stylePage = File(_stylePagePath).readAsStringSync();
      final desktopTheme = File(_desktopThemePath).readAsStringSync();
      expect(hubPage, isNot(contains('BottomSpecBar')));
      expect(stylePage, isNot(contains('BottomSpecBar')));
      expect(hubComponents, isNot(contains('Frosted')));
      expect(hubPage, isNot(contains('Frosted')));
      for (final symbol in [
        'glassPanelDecoration',
        'glassCardDecoration',
        'frostedSidebarDecoration',
        'frostedEditorDecoration',
      ]) {
        expect(desktopTheme, isNot(contains(symbol)), reason: symbol);
      }
    });
  });

  group('作品资料总览页', () {
    testWidgets('只有唯一“去写作”主按钮，卡片为纸面样式且去除重复动作文案', (tester) async {
      _useDesktopSize(tester);
      _registerRoutes();
      await _pumpPage(tester, const WorkSettingsHubPage(), withContent: true);

      expect(find.text('去写作'), findsOneWidget);
      expect(find.text('继续写作'), findsNothing);
      expect(find.text('进入编辑'), findsNothing);
      expect(find.text('进入写作'), findsNothing);
      expect(find.text('导出与备份'), findsOneWidget);

      final filledButtons = _filledButtons();
      expect(filledButtons, findsOneWidget);
      expect(
        find.descendant(of: filledButtons, matching: find.text('去写作')),
        findsOneWidget,
      );

      expect(find.textContaining('大纲规划'), findsOneWidget);
      expect(find.textContaining('人物库'), findsWidgets);
      expect(find.textContaining('世界观'), findsWidgets);
      expect(find.textContaining('文风设置'), findsWidgets);
      expect(find.textContaining('11 个角色原型'), findsNothing);
      expect(find.textContaining('东方含蓄文青风'), findsNothing);

      final header = tester.widget<DesktopHeaderBar>(
        find.byType(DesktopHeaderBar),
      );
      expect(header.tabs, const ['书架', '作品资料', '编辑']);
      expect(header.activeTabIndex, 1);

      final shell = tester.widget<DesktopShellFrame>(
        find.byType(DesktopShellFrame),
      );
      expect(shell.statusBar, isNull);
      expect(find.byType(BottomSpecBar), findsNothing);
      expect(find.text('潮声账本 · 正文尚未生成'), findsOneWidget);

      final palette = desktopPalette(
        tester.element(find.byType(WorkSettingsHubPage)),
      );
      for (final cardType in [
        WorkSettingsCharacterCard,
        WorkSettingsChapterCard,
      ]) {
        final cardFinder = find.byType(cardType);
        expect(cardFinder, findsOneWidget, reason: '$cardType');
        expect(
          find.descendant(
            of: cardFinder,
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );
        final inkFinder = find.descendant(
          of: cardFinder,
          matching: find.byType(Ink),
        );
        expect(inkFinder, findsOneWidget, reason: '$cardType');
        final decoration = tester.widget<Ink>(inkFinder).decoration;
        expect(decoration, isA<BoxDecoration>(), reason: '$cardType');
        expect(
          (decoration! as BoxDecoration).color,
          palette.surface,
          reason: '$cardType 应使用纸面卡片底色',
        );
      }
    });

    testWidgets('章节卡片整卡可点击并跳转到对应章节工作台', (tester) async {
      _useDesktopSize(tester);
      _registerRoutes();
      final registry = await _pumpPage(
        tester,
        const WorkSettingsHubPage(),
        withContent: true,
      );
      final workspace = registry.resolve<AppWorkspaceStore>();
      final scene = workspace.scenes.single;

      await tester.tap(find.text('第一章 初章'));
      await tester.pumpAndSettle();

      expect(workspace.currentScene.id, scene.id);
      expect(find.text('工作台目标页'), findsOneWidget);
    });

    testWidgets('角色卡片与“去写作”按钮可跳转到对应页面', (tester) async {
      _useDesktopSize(tester);
      _registerRoutes();
      await _pumpPage(tester, const WorkSettingsHubPage(), withContent: true);

      await tester.tap(find.text('林澄'));
      await tester.pumpAndSettle();
      expect(find.text('人物库目标页'), findsOneWidget);
    });

    testWidgets('“去写作”按钮进入工作台', (tester) async {
      _useDesktopSize(tester);
      _registerRoutes();
      await _pumpPage(tester, const WorkSettingsHubPage(), withContent: true);

      await tester.tap(find.byKey(WorkSettingsHubPage.goWriteButtonKey));
      await tester.pumpAndSettle();
      expect(find.text('工作台目标页'), findsOneWidget);
    });

    testWidgets('顶部标签“书架”“编辑”可返回书架并进入工作台', (tester) async {
      _useDesktopSize(tester);
      _registerRoutes();
      await _pumpPage(
        tester,
        const _LauncherPage(page: WorkSettingsHubPage(), buttonLabel: '打开资料页'),
      );

      await tester.tap(find.text('打开资料页'));
      await tester.pumpAndSettle();
      expect(find.byType(WorkSettingsHubPage), findsOneWidget);

      await tester.tap(find.text('书架'));
      await tester.pumpAndSettle();
      expect(find.byType(WorkSettingsHubPage), findsNothing);
      expect(find.text('打开资料页'), findsOneWidget);

      await tester.tap(find.text('打开资料页'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      expect(find.text('工作台目标页'), findsOneWidget);
    });
  });

  group('子页返回与资料标签', () {
    final pages = <String, Widget>{
      '人物库': const CharacterLibraryPage(),
      '世界观': const WorldbuildingPage(),
      '文风设置': const ReferenceMaterialsPage(),
    };
    for (final entry in pages.entries) {
      testWidgets('${entry.key}页面显示返回按钮，“作品资料”标签进入总览', (tester) async {
        _useDesktopSize(tester);
        _registerRoutes();
        await _pumpPage(
          tester,
          _LauncherPage(page: entry.value, buttonLabel: '打开子页'),
          withContent: true,
        );

        await tester.tap(find.text('打开子页'));
        await tester.pumpAndSettle();
        final header = tester.widget<DesktopHeaderBar>(
          find.byType(DesktopHeaderBar),
        );
        expect(header.showBackButton, isTrue);
        expect(header.tabs, const ['书架', '作品资料', '编辑']);
        expect(header.activeTabIndex, 1);
        expect(find.byType(BackButton), findsOneWidget);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('打开子页'), findsOneWidget);

        await tester.tap(find.text('打开子页'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('作品资料'));
        await tester.pumpAndSettle();
        expect(find.text('作品资料总览目标页'), findsOneWidget);
      });
    }
  });

  group('文风设置页', () {
    testWidgets('顶部标签统一、单主按钮、手动弹窗带备注标签', (tester) async {
      _useDesktopSize(tester);
      _registerRoutes();
      await _pumpPage(tester, const ReferenceMaterialsPage());

      final header = tester.widget<DesktopHeaderBar>(
        find.byType(DesktopHeaderBar),
      );
      expect(header.tabs, const ['书架', '作品资料', '编辑']);
      expect(header.activeTabIndex, 1);
      expect(find.text('文风设置'), findsOneWidget);

      final shell = tester.widget<DesktopShellFrame>(
        find.byType(DesktopShellFrame),
      );
      expect(shell.statusBar, isNull);
      expect(find.byType(BottomSpecBar), findsNothing);
      expect(find.text('东方含蓄文青风 · 已启用'), findsOneWidget);

      final filledButtons = _filledButtons();
      expect(filledButtons, findsOneWidget);
      expect(
        find.descendant(of: filledButtons, matching: find.text('从精校正文校准文风')),
        findsOneWidget,
      );
      expect(find.text('手动创建文风档案'), findsOneWidget);

      await tester.tap(
        find.byKey(ReferenceMaterialsPage.createManualButtonKey),
      );
      await tester.pumpAndSettle();
      expect(find.text('创建文风档案'), findsOneWidget);
      final fields = tester.widgetList<TextField>(find.byType(TextField));
      expect(fields, hasLength(2));
      expect(
        fields.where((field) => field.decoration?.labelText == '备注（选填）'),
        hasLength(1),
      );
      final controllers = [for (final field in fields) field.controller!];

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      for (final controller in controllers) {
        expect(() => controller.addListener(() {}), throwsFlutterError);
      }
    });

    testWidgets('顶部标签“书架”返回书架且不重复打开总览，“编辑”进入工作台', (tester) async {
      _useDesktopSize(tester);
      _registerRoutes();
      await _pumpPage(
        tester,
        const _LauncherPage(
          page: ReferenceMaterialsPage(),
          buttonLabel: '打开文风页',
        ),
      );

      await tester.tap(find.text('打开文风页'));
      await tester.pumpAndSettle();
      expect(find.byType(ReferenceMaterialsPage), findsOneWidget);

      await tester.tap(find.text('书架'));
      await tester.pumpAndSettle();
      expect(find.byType(ReferenceMaterialsPage), findsNothing);
      expect(find.text('作品资料总览目标页'), findsNothing);
      expect(find.text('打开文风页'), findsOneWidget);

      await tester.tap(find.text('打开文风页'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      expect(find.text('工作台目标页'), findsOneWidget);
    });
  });
}

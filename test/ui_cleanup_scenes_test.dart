import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/navigation/app_navigator.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/desktop_status_modal.dart';
import 'package:novel_writer/app/widgets/desktop_theme.dart';
import 'package:novel_writer/features/scenes/presentation/scene_management_page.dart';

import 'test_support/test_registry.dart';

void main() {
  setUp(() {
    AppNavigator.register(
      AppRoutes.workbench,
      (context, arguments) =>
          const Scaffold(body: Center(child: Text('写作台占位页'))),
    );
  });

  testWidgets('outline page keeps one primary action and one go-write entry', (
    tester,
  ) async {
    await _setSurface(tester, const Size(1440, 1000));
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '大纲入口整理');
    workspace.createScene(
      '归航',
      chapterLabel: '第 1 章 / 场景 01',
      volumeTitle: '第一卷 海港',
    );
    workspace.createScene(
      '去信',
      chapterLabel: '第 2 章 / 场景 02',
      volumeTitle: '第一卷 海港',
      summary: '旧摘要内容',
    );
    await _pumpPage(tester, registry);

    expect(find.text('大纲规划'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '去写作'), findsOneWidget);
    expect(find.byKey(SceneManagementPage.goWriteButtonKey), findsOneWidget);
    expect(find.byTooltip('去写作'), findsOneWidget);
    expect(find.text('去写这一章'), findsNothing);
    expect(find.text('打开工作台'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, '多章批量生成'), findsOneWidget);
    expect(find.byTooltip('多章批量生成'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '新建章节'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SceneListButton),
        matching: find.text('第一卷 海港 · 第 2 章 / 场景 02 · 去信'),
      ),
      findsOneWidget,
    );
    expect(find.text('本章共 1 个场景'), findsNWidgets(2));

    await tester.tap(find.byKey(SceneManagementPage.goWriteButtonKey));
    await tester.pumpAndSettle();
    expect(find.text('写作台占位页'), findsOneWidget);
  });

  testWidgets(
    'summary dialog saves an empty summary when the field is cleared',
    (tester) async {
      await _setSurface(tester, const Size(1400, 1000));
      const openKey = ValueKey<String>('open-summary-dialog');
      final confirmed = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                key: openKey,
                onPressed: () => showSummaryDialog(
                  context,
                  initialValue: '旧摘要内容',
                  onConfirm: confirmed.add,
                  fieldKey: SceneManagementPage.sceneSummaryFieldKey,
                ),
                child: const Text('打开摘要弹窗'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(openKey));
      await tester.pumpAndSettle();
      expect(find.text('编辑章节摘要'), findsOneWidget);
      final field = find.byKey(SceneManagementPage.sceneSummaryFieldKey);
      expect(tester.widget<TextField>(field).controller!.text, '旧摘要内容');

      await tester.enterText(field, '');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();

      expect(confirmed, ['']);
      expect(find.byType(DesktopModalDialog), findsNothing);
    },
  );

  testWidgets(
    'clearing the summary from the outline page removes the old summary',
    (tester) async {
      await _setSurface(tester, const Size(1440, 1000));
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '清空摘要');
      workspace.createScene('归航', summary: '旧摘要内容');
      await _pumpPage(tester, registry);

      expect(find.text('旧摘要内容'), findsOneWidget);
      await tester.tap(find.byKey(SceneManagementPage.sceneSummaryButtonKey));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(SceneManagementPage.sceneSummaryFieldKey),
        '',
      );
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();

      expect(find.text('旧摘要内容'), findsNothing);
      expect(workspace.currentScene.summary, '');
    },
  );

  testWidgets(
    'delete confirmation uses danger styling and names the affected scene',
    (tester) async {
      await _setSurface(tester, const Size(1440, 1000));
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '删除场景确认');
      workspace.createScene(
        '归航',
        chapterLabel: '第 1 章 / 场景 01',
        volumeTitle: '第一卷 海港',
      );
      workspace.createScene(
        '去信',
        chapterLabel: '第 2 章 / 场景 02',
        volumeTitle: '第一卷 海港',
      );
      await _pumpPage(tester, registry);

      await tester.tap(find.byKey(SceneManagementPage.deleteSceneButtonKey));
      await tester.pumpAndSettle();

      expect(find.byType(DesktopModalDialog), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(DesktopModalDialog),
          matching: find.text('删除章节'),
        ),
        findsOneWidget,
      );
      expect(find.text('待删除场景'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(DesktopModalDialog),
          matching: find.text('第一卷 海港 · 第 2 章 / 场景 02 · 去信'),
        ),
        findsOneWidget,
      );
      final confirmFinder = find.widgetWithText(FilledButton, '确认删除');
      expect(confirmFinder, findsOneWidget);
      final palette = desktopPalette(
        tester.element(find.byType(DesktopModalDialog)),
      );
      final confirmButton = tester.widget<FilledButton>(confirmFinder);
      expect(
        confirmButton.style?.backgroundColor?.resolve(<WidgetState>{}),
        palette.danger,
      );

      await tester.tap(confirmFinder);
      await tester.pumpAndSettle();
      expect(find.byType(DesktopModalDialog), findsNothing);
      expect(workspace.scenes, hasLength(1));
    },
  );
}

Future<void> _setSurface(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpPage(WidgetTester tester, ServiceRegistry registry) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [serviceRegistryProvider.overrideWithValue(registry)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const SceneManagementPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

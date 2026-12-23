import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/navigation/app_navigator.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/desktop_shell.dart';
import 'package:novel_writer/features/projects/presentation/project_list_components.dart';
import 'package:novel_writer/features/projects/presentation/project_list_page.dart';

import 'test_support/test_registry.dart';

class _RecordingNavigatorObserver extends NavigatorObserver {
  final events = <String>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    events.add('push:${route.runtimeType}');
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    events.add('pop:${route.runtimeType}');
  }
}

Future<ServiceRegistry> _pumpShelf(
  WidgetTester tester, {
  List<String> titles = const [],
  NavigatorObserver? observer,
  AppSettingsStore? settingsStore,
  ProjectListUiState uiState = ProjectListUiState.ready,
}) async {
  await tester.binding.setSurfaceSize(const Size(1280, 720));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final registry = createTestRegistry();
  addTearDown(registry.disposeAll);
  if (settingsStore != null) {
    registry.registerSingleton(settingsStore);
  }
  final workspace = registry.resolve<AppWorkspaceStore>();
  for (final title in titles) {
    workspace.createProject(projectName: title, genre: '悬疑');
  }
  final store = registry.resolve<AppSettingsStore>();
  await store.setOnboardingCompleted(true);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [serviceRegistryProvider.overrideWithValue(registry)],
      child: MaterialApp(
        theme: AppTheme.light(),
        navigatorObservers: [?observer],
        home: ProjectListPage(uiState: uiState),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return registry;
}

void main() {
  setUp(() {
    AppNavigator.register(AppRoutes.settings, (context, arguments) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('AI 设置页'),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('返回书架'),
              ),
            ],
          ),
        ),
      );
    });
  });

  testWidgets('shelf card keeps title visible and exposes a keyboard menu', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var opened = 0;
    var details = 0;
    var deleted = 0;
    final project = ProjectRecord(
      id: 'project-1',
      sceneId: 'scene-1',
      title: '很长很长的灯塔守夜人故事标题',
      genre: '悬疑',
      summary: '',
      recentLocation: '第 1 章 / 场景 01',
      lastOpenedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 280,
              height: ProjectListPage.shelfCardHeight,
              child: ProjectShelfCard(
                project: project,
                onTap: () => opened++,
                onSecondaryTap: (_) {},
                onOpenDetails: () => details++,
                onDelete: () => deleted++,
              ),
            ),
          ),
        ),
      ),
    );

    final cardRect = tester.getRect(find.byType(ProjectShelfCard));
    expect(cardRect.height, inInclusiveRange(216, 240));
    final titleRect = tester.getRect(find.text(project.title));
    expect(titleRect.top, greaterThanOrEqualTo(cardRect.top));
    expect(titleRect.bottom, lessThanOrEqualTo(cardRect.bottom));
    final moreButton = find.byKey(ProjectShelfCard.moreMenuButtonKey);
    expect(moreButton, findsOneWidget);
    expect(tester.getRect(moreButton).overlaps(cardRect), isTrue);

    await tester.tap(moreButton);
    await tester.pumpAndSettle();
    expect(find.text('打开作品'), findsOneWidget);
    expect(find.text('作品资料'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    await tester.tap(find.text('作品资料'));
    await tester.pumpAndSettle();
    expect(details, 1);

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(opened, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('作品资料'), findsOneWidget);
  });

  testWidgets(
    'shelf grid fits at 1280x720 and delete uses a plain confirm dialog',
    (tester) async {
      await _pumpShelf(tester, titles: ['灯塔守夜人']);
      final card = find.byType(ProjectShelfCard);
      expect(card, findsOneWidget);
      final cardRect = tester.getRect(card);
      expect(cardRect.height, ProjectListPage.shelfCardHeight);
      expect(cardRect.height, inInclusiveRange(216, 240));
      expect(cardRect.bottom, lessThanOrEqualTo(720));
      final titleRect = tester.getRect(find.text('灯塔守夜人'));
      expect(titleRect.top, greaterThanOrEqualTo(cardRect.top));
      expect(titleRect.bottom, lessThanOrEqualTo(cardRect.bottom));

      final moreButton = find.byKey(ProjectShelfCard.moreMenuButtonKey);
      expect(moreButton, findsOneWidget);
      await tester.tap(moreButton);
      await tester.pumpAndSettle();
      expect(find.text('打开作品'), findsOneWidget);
      expect(find.text('作品资料'), findsOneWidget);
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();

      expect(find.text('删除对象'), findsNothing);
      expect(find.text('删除说明'), findsNothing);
      expect(find.textContaining('只移除《灯塔守夜人》在本地书架中的记录'), findsOneWidget);
      expect(find.textContaining('不会删除你手动导出的文件'), findsOneWidget);
      final confirm = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '删除'),
      );
      final danger = desktopPalette(tester.element(find.byType(Dialog))).danger;
      final background = confirm.style?.backgroundColor?.resolve(
        <WidgetState>{},
      );
      expect(background, danger);
    },
  );

  testWidgets(
    'startup AI notice stays above the grid with a single concise message',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      late AppSettingsStore store;
      store = AppSettingsStore(
        storage: InMemoryAppSettingsStorage(),
        discoverAcpAgent: () async {
          store.reportStartupDiscoveryProbing(AcpAgent.agy);
          return null;
        },
      );
      final ready = Completer<void>();
      final notFound = Completer<void>();
      void onStoreChanged() {
        if (store.isReady && !ready.isCompleted) ready.complete();
        if (store.startupDiscoveryState.phase ==
                AcpStartupDiscoveryPhase.notFound &&
            !notFound.isCompleted) {
          notFound.complete();
        }
      }

      store.addListener(onStoreChanged);
      await tester.runAsync(() => ready.future);
      await tester.runAsync(() => notFound.future);
      store.removeListener(onStoreChanged);

      await _pumpShelf(tester, titles: ['灯塔守夜人'], settingsStore: store);
      final banner = find.byKey(ProjectListPage.startupDiscoveryCardKey);
      expect(banner, findsOneWidget);
      final bannerRect = tester.getRect(banner);
      final cardRect = tester.getRect(find.byType(ProjectShelfCard).first);
      expect(bannerRect.overlaps(cardRect), isFalse);
      expect(bannerRect.bottom, lessThanOrEqualTo(cardRect.top));
      expect(find.text('未发现可用的本地 AI 工具'), findsOneWidget);
      expect(find.text('未找到本地 AI 工具，请手动配置'), findsNothing);
      expect(find.widgetWithText(FilledButton, '手动配置'), findsOneWidget);
      expect(find.byTooltip('关闭提示'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'database failure reuses the shelf shell with one notice and retry',
    (tester) async {
      await _pumpShelf(tester, uiState: ProjectListUiState.databaseReadFailed);
      expect(find.text('书架数据读取失败，请重试。'), findsOneWidget);
      expect(find.byKey(ProjectListPage.retryButtonKey), findsOneWidget);
      expect(find.text('最近编辑'), findsNothing);
      expect(find.byType(DesktopStatusStrip), findsNothing);
      expect(find.text('等待恢复本地索引'), findsNothing);
      expect(find.text('书架未加载'), findsNothing);
    },
  );

  testWidgets(
    'book discussion closes before opening AI settings and resumes after return',
    (tester) async {
      final observer = _RecordingNavigatorObserver();
      await _pumpShelf(tester, observer: observer);
      const inputKey = ValueKey('book-chat-input');
      const idea = '灯塔里住着一位老人。';
      await tester.tap(find.byKey(ProjectListPage.newProjectButtonKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('构建完整作品'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(inputKey), idea);
      await tester.pump();
      await tester.tap(find.text('发送'));
      await tester.pumpAndSettle();
      expect(find.text('请先配置可用的 AI 连接，再继续对话。'), findsOneWidget);

      final settingsButton = find.descendant(
        of: find.byType(Dialog),
        matching: find.widgetWithText(TextButton, 'AI 设置'),
      );
      expect(settingsButton, findsOneWidget);
      final baseline = observer.events.length;
      await tester.tap(settingsButton);
      await tester.pumpAndSettle();

      expect(find.byKey(inputKey), findsNothing);
      expect(find.text('AI 设置页'), findsOneWidget);
      expect(find.byType(Dialog, skipOffstage: false), findsNothing);
      final change = observer.events.sublist(baseline);
      final popIndex = change.indexWhere((event) => event.startsWith('pop:'));
      final pushIndex = change.indexWhere((event) => event.startsWith('push:'));
      expect(popIndex, isNonNegative);
      expect(pushIndex, greaterThan(popIndex));
      expect(change.where((event) => event.startsWith('push:')), hasLength(1));

      await tester.tap(find.text('返回书架'));
      await tester.pumpAndSettle();
      expect(find.byKey(inputKey), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byKey(inputKey)).controller!.text,
        idea,
      );
      expect(find.text('请先配置可用的 AI 连接，再继续对话。'), findsNothing);
    },
  );
}

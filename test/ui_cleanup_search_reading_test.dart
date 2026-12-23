import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/navigation/app_navigator.dart';
import 'package:novel_writer/app/navigation/reading_route_data.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/fulltext_search_service.dart';
import 'package:novel_writer/app/state/fulltext_search_storage.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/desktop_status_modal.dart';
import 'package:novel_writer/app/widgets/desktop_theme.dart';
import 'package:novel_writer/features/reading/presentation/reading_mode_page.dart';
import 'package:novel_writer/features/search/presentation/fulltext_search_page.dart';
import 'package:sqlite3/sqlite3.dart';

import 'test_support/authoring_search_fixture.dart';
import 'test_support/test_registry.dart';

void main() {
  group('全文搜索筛选自动重搜', () {
    late Database db;
    late _FakeFulltextSearchService service;
    late ServiceRegistry registry;
    late ProviderContainer container;

    setUp(() {
      db = openSearchFixtureDatabase();
      service = _FakeFulltextSearchService(db);
      registry = _createRegistry(searchService: service);
      container = ProviderContainer(
        overrides: [serviceRegistryProvider.overrideWithValue(registry)],
      );
    });

    tearDown(() {
      container.dispose();
      registry.disposeAll();
      db.dispose();
    });

    test('查询非空时筛选变化自动重搜并保持 loading 状态', () async {
      final notifier = container.read(fulltextSearchProvider.notifier);
      final row = _resultRow(sceneId: 'scene-1');
      service.rows = [row];
      notifier.updateQuery('灯塔');
      await notifier.search();
      expect(service.invocations, hasLength(1));
      expect(container.read(fulltextSearchProvider).results, isNotNull);

      service.holdNext = true;
      notifier.updateCharacterFilter('林岚');
      expect(service.invocations, hasLength(2));
      expect(service.invocations.last.characterFilter, '林岚');
      final loading = container.read(fulltextSearchProvider);
      expect(loading.isLoading, isTrue);
      expect(loading.results, isNull);
      expect(loading.error, isNull);

      service.pending.removeLast().complete(
        FulltextSearchResultSet(
          rows: [row],
          totalCount: 1,
          page: 0,
          pageSize: 20,
        ),
      );
      await pumpEventQueue();
      final loaded = container.read(fulltextSearchProvider);
      expect(loaded.isLoading, isFalse);
      expect(loaded.results, isNotNull);
      expect(loaded.results!.rows, hasLength(1));

      service.holdNext = true;
      notifier.updateChapterRange(start: 1, end: 3);
      expect(service.invocations, hasLength(3));
      expect(service.invocations.last.chapterRangeStart, 1);
      expect(service.invocations.last.chapterRangeEnd, 3);
      service.pending.removeLast().complete(
        const FulltextSearchResultSet(
          rows: [],
          totalCount: 0,
          page: 0,
          pageSize: 20,
        ),
      );
      await pumpEventQueue();
      final empty = container.read(fulltextSearchProvider);
      expect(empty.isLoading, isFalse);
      expect(empty.results, isNotNull);
      expect(empty.results!.rows, isEmpty);
      expect(empty.error, isNull);
    });

    test('查询为空时筛选变化不自动搜索', () async {
      final notifier = container.read(fulltextSearchProvider.notifier);
      notifier.updateCharacterFilter('林岚');
      notifier.updateChapterRange(start: 1, end: 2);
      await pumpEventQueue();
      expect(service.invocations, isEmpty);
      final state = container.read(fulltextSearchProvider);
      expect(state.results, isNull);
      expect(state.isLoading, isFalse);
      expect(state.error, isNull);
    });

    test('筛选触发搜索失败时保留错误并清空旧结果', () async {
      final notifier = container.read(fulltextSearchProvider.notifier);
      service.rows = [_resultRow(sceneId: 'scene-1')];
      notifier.updateQuery('灯塔');
      await notifier.search();
      expect(container.read(fulltextSearchProvider).results, isNotNull);

      service.errorToThrow = StateError('数据库被占用');
      notifier.updateCharacterFilter('林岚');
      await pumpEventQueue();
      final state = container.read(fulltextSearchProvider);
      expect(state.isLoading, isFalse);
      expect(state.results, isNull);
      expect(state.error, contains('搜索失败'));
      expect(state.error, contains('数据库被占用'));
    });
  });

  group('全文搜索界面清理', () {
    testWidgets('结果卡片不显示相关度百分比且多角色名不溢出', (tester) async {
      final db = openSearchFixtureDatabase();
      addTearDown(db.dispose);
      final service = _FakeFulltextSearchService(db);
      final registry = _createRegistry(searchService: service);
      addTearDown(registry.disposeAll);
      service.rows = [
        _resultRow(
          chapterIndex: 1,
          chapterTitle: '第一章 很长很长的章节标题用来占满横向空间',
          sceneId: 'scene-long',
          sceneTitle: '雨夜灯塔旧港重逢',
          characterNames: '林长风,苏明月,顾星河,白露,沈清秋,陆离,江晚舟,叶知秋,温言,谢云归,许长安,宋玉书',
          snippet: '雨夜里，<mark>灯塔</mark>在旧港尽头亮起，照见归航的船。',
          score: 0.9876,
        ),
      ];

      await _pumpSearchPage(tester, registry, size: const Size(560, 760));
      await tester.enterText(
        find.byKey(FulltextSearchPage.searchFieldKey),
        '灯塔',
      );
      await tester.tap(find.byKey(FulltextSearchPage.searchButtonKey));
      await tester.pumpAndSettle();

      expect(find.byKey(FulltextSearchPage.resultListViewKey), findsOneWidget);
      expect(find.text('雨夜灯塔旧港重逢'), findsOneWidget);
      expect(find.textContaining(RegExp(r'\d+%')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('章节范围对话框使用 DesktopModalDialog 且字段有标签', (tester) async {
      final db = openSearchFixtureDatabase();
      addTearDown(db.dispose);
      final service = _FakeFulltextSearchService(db);
      final registry = _createRegistry(searchService: service);
      addTearDown(registry.disposeAll);

      await _pumpSearchPage(tester, registry);
      await tester.tap(find.text('章节范围'));
      await tester.pumpAndSettle();

      expect(find.byType(DesktopModalDialog), findsOneWidget);
      final startField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == '起始章节',
      );
      final endField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == '结束章节',
      );
      expect(startField, findsOneWidget);
      expect(endField, findsOneWidget);

      await tester.enterText(startField, '2');
      await tester.enterText(endField, '5');
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      expect(find.byType(DesktopModalDialog), findsNothing);
      expect(find.text('第 2 - 5 章'), findsOneWidget);
      expect(service.invocations, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('搜索错误显示可理解提示并可展开查看原始详情', (tester) async {
      final db = openSearchFixtureDatabase();
      addTearDown(db.dispose);
      final service = _FakeFulltextSearchService(db);
      final registry = _createRegistry(searchService: service);
      addTearDown(registry.disposeAll);
      service.errorToThrow = StateError('磁盘只读');

      await _pumpSearchPage(tester, registry);
      await tester.enterText(
        find.byKey(FulltextSearchPage.searchFieldKey),
        '灯塔',
      );
      await tester.tap(find.byKey(FulltextSearchPage.searchButtonKey));
      await tester.pumpAndSettle();

      expect(find.text('搜索失败，请稍后重试'), findsOneWidget);
      expect(find.text('未找到匹配结果'), findsNothing);
      await tester.tap(find.text('查看错误详情'));
      await tester.pumpAndSettle();
      final details = tester.widget<SelectableText>(
        find.byType(SelectableText),
      );
      expect(details.data, contains('磁盘只读'));
    });

    testWidgets('点击结果打开阅读模式并定位高亮命中句，返回后可继续打开其他结果', (tester) async {
      final db = openSearchFixtureDatabase();
      addTearDown(db.dispose);
      final service = _FakeFulltextSearchService(db);
      final registry = _createRegistry(searchService: service);
      addTearDown(registry.disposeAll);

      final workspace = registry.resolve<AppWorkspaceStore>();
      final project = workspace.createProject(
        projectId: 'proj-nav',
        projectName: '夜航',
      );
      workspace.renameCurrentScene('第一场');
      workspace.createScene(
        '第二场',
        chapterLabel: '第 2 章 / 场景 01',
        selectNewScene: false,
      );
      final scenes = workspace.scenes;
      expect(scenes, hasLength(2));
      final firstScene = scenes.first;
      final secondScene = scenes.last;
      const firstText = '她在灯塔下等待黎明。';
      final secondText = '${'甲' * 230}灯塔在雨夜亮起。${'乙' * 40}';
      final draftStore = registry.resolve<AppDraftStore>();
      await draftStore.importTextForScope(
        sceneScopeId: '${project.id}::${firstScene.id}',
        text: firstText,
      );
      await draftStore.importTextForScope(
        sceneScopeId: '${project.id}::${secondScene.id}',
        text: secondText,
      );
      service.rows = [
        _resultRow(
          chapterIndex: 1,
          chapterTitle: '第 1 章',
          sceneId: firstScene.id,
          sceneTitle: '第一场',
          characterNames: '林岚',
          snippet: '...<mark>灯塔</mark>...',
          score: 0.8,
        ),
        _resultRow(
          chapterIndex: 2,
          chapterTitle: '第 2 章',
          sceneId: secondScene.id,
          sceneTitle: '第二场',
          characterNames: '林岚,顾星河',
          snippet: '...<mark>灯塔</mark>在雨夜亮起...',
          score: 0.9,
        ),
      ];
      AppNavigator.register(
        AppRoutes.reading,
        (context, args) =>
            ReadingModePage(session: args as ReadingSessionData?),
      );

      await _pumpSearchPage(tester, registry, size: const Size(1100, 800));
      await tester.enterText(
        find.byKey(FulltextSearchPage.searchFieldKey),
        '灯塔',
      );
      await tester.tap(find.byKey(FulltextSearchPage.searchButtonKey));
      await tester.pumpAndSettle();

      await tester.tap(find.text('第二场'));
      await tester.pumpAndSettle();

      expect(find.byKey(ReadingModePage.pageBodyKey), findsOneWidget);
      expect(find.text('第 2 / 2 页'), findsOneWidget);
      expect(_highlightedTexts(tester), contains('灯塔'));

      await tester.tap(find.byKey(ReadingModePage.closeButtonKey));
      await tester.pumpAndSettle();
      expect(find.byKey(FulltextSearchPage.searchFieldKey), findsOneWidget);
      expect(find.text('第一场'), findsOneWidget);
      expect(service.invocations, hasLength(1));

      await tester.tap(find.text('第一场'));
      await tester.pumpAndSettle();
      expect(find.byKey(ReadingModePage.pageBodyKey), findsOneWidget);
      expect(find.text('单页'), findsOneWidget);
      expect(_highlightedTexts(tester), contains('灯塔'));
      expect(find.textContaining('夜航'), findsOneWidget);
    });
  });

  group('阅读模式界面与主题', () {
    testWidgets('移除正文提示卡片，正文列宽不超过 720 且居中，顶栏标题居中', (tester) async {
      const session = ReadingSessionData(
        projectTitle: '月潮回声',
        initialSceneId: 'scene-01',
        documents: [
          ReadingSceneDocument(
            sceneId: 'scene-01',
            locationLabel: '第 1 章 · 风暴前夜',
            text: '她推开仓库门，雨水顺着袖口滴进掌心。',
          ),
        ],
      );
      await _pumpReading(tester, session, size: const Size(1400, 900));

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget.runtimeType.toString() == 'ReadingInlineNoticeCard',
        ),
        findsNothing,
      );
      expect(find.textContaining('单页阅读'), findsNothing);
      expect(find.textContaining('当前章节内容较短'), findsNothing);
      expect(find.textContaining('章节边界'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(ReadingModePage),
          matching: find.byType(Spacer),
        ),
        findsNothing,
      );

      final pageRect = tester.getRect(find.byKey(ReadingModePage.pageBodyKey));
      final columnRect = tester.getRect(
        find.byKey(ReadingModePage.contentColumnKey),
      );
      expect(columnRect.width, closeTo(ReadingModePage.maxContentWidth, 0.5));
      expect(columnRect.center.dx, closeTo(pageRect.center.dx, 0.5));
      expect(pageRect.width, greaterThan(columnRect.width));

      final titleFinder = find.text('月潮回声 · 第 1 章 · 风暴前夜');
      expect(titleFinder, findsOneWidget);
      final scaffoldRect = tester.getRect(find.byType(Scaffold));
      final titleRect = tester.getRect(titleFinder);
      expect(titleRect.center.dx, closeTo(scaffoldRect.center.dx, 0.5));
      final closeRect = tester.getRect(
        find.byKey(ReadingModePage.closeButtonKey),
      );
      expect(closeRect.center.dx, lessThan(titleRect.center.dx));
      expect(tester.takeException(), isNull);
    });

    for (final entry in <String, ThemeData>{
      '浅色': AppTheme.light(),
      '暗色': AppTheme.dark(),
      '黑洞': AppTheme.blackHole(),
    }.entries) {
      testWidgets('${entry.key}主题使用语义调色板且正文对比度可读', (tester) async {
        final theme = entry.value;
        final palette = theme.extension<DesktopPalette>()!;
        const session = ReadingSessionData(
          projectTitle: '月潮回声',
          initialSceneId: 'scene-01',
          documents: [
            ReadingSceneDocument(
              sceneId: 'scene-01',
              locationLabel: '第 1 章 · 风暴前夜',
              text: '她在灯塔下等待黎明。',
            ),
          ],
        );
        await _pumpReading(
          tester,
          session,
          theme: theme,
          size: const Size(1000, 800),
        );

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.backgroundColor, palette.canvas);
        final pageBody = tester.widget<Container>(
          find.byKey(ReadingModePage.pageBodyKey),
        );
        final pageDecoration = pageBody.decoration! as BoxDecoration;
        expect(pageDecoration.color, palette.surface);
        final contentText = tester.widget<Text>(
          find.byKey(ReadingModePage.contentTextKey),
        );
        final textColor = contentText.style!.color!;
        expect(textColor, palette.foregroundPrimary);
        expect(
          _contrastRatio(textColor, palette.surface),
          greaterThanOrEqualTo(4.5),
        );
        if (theme.brightness == Brightness.dark) {
          expect(
            palette.canvas.computeLuminance(),
            lessThan(palette.foregroundPrimary.computeLuminance()),
          );
        } else {
          expect(
            palette.canvas.computeLuminance(),
            greaterThan(palette.foregroundPrimary.computeLuminance()),
          );
        }

        final footer = tester.widget<Container>(
          find.byKey(ReadingModePage.footerBarKey),
        );
        final footerDecoration = footer.decoration! as BoxDecoration;
        expect(footerDecoration.color, palette.subtle);
        final footerText = tester.widget<Text>(
          find
              .descendant(
                of: find.byKey(ReadingModePage.boundaryHintKey),
                matching: find.byType(Text),
              )
              .first,
        );
        expect(footerText.style!.color, palette.tertiaryText);
        expect(
          _contrastRatio(palette.tertiaryText, palette.subtle),
          greaterThanOrEqualTo(4.5),
        );
        final indicator = tester.widget<Text>(
          find.byKey(ReadingModePage.pageIndicatorKey),
        );
        expect(indicator.style!.color, palette.secondaryText);
        expect(
          _contrastRatio(palette.secondaryText, palette.subtle),
          greaterThanOrEqualTo(4.5),
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('目标偏移失效时按命中文本跳转到对应页并高亮', (tester) async {
      final text = '${'甲' * 230}灯塔在雨夜亮起。${'乙' * 40}';
      await _pumpReading(
        tester,
        ReadingSessionData(
          projectTitle: '夜航',
          initialSceneId: 'scene-02',
          documents: [
            ReadingSceneDocument(
              sceneId: 'scene-02',
              locationLabel: '第 2 章 · 雨夜',
              text: text,
            ),
          ],
          targetOffset: 9999,
          targetMatchText: '灯塔',
        ),
        size: const Size(1000, 700),
      );

      expect(find.text('第 2 / 2 页'), findsOneWidget);
      expect(_highlightedTexts(tester), ['灯塔']);
    });

    testWidgets('跨分页命中会定位到页并在对应页高亮命中片段', (tester) async {
      final text = '${'甲' * 219}灯塔${'乙' * 100}';
      await _pumpReading(
        tester,
        ReadingSessionData(
          projectTitle: '夜航',
          initialSceneId: 'scene-01',
          documents: [
            ReadingSceneDocument(
              sceneId: 'scene-01',
              locationLabel: '第 1 章 · 雨夜',
              text: text,
            ),
          ],
          targetOffset: 219,
          targetMatchText: '灯塔',
          targetQuery: '灯塔',
        ),
        size: const Size(1000, 700),
      );

      expect(find.text('第 1 / 2 页'), findsOneWidget);
      expect(_highlightedTexts(tester), ['灯']);
      await tester.tap(find.byKey(ReadingModePage.nextHotzoneKey));
      await tester.pumpAndSettle();
      expect(find.text('第 2 / 2 页'), findsOneWidget);
      expect(_highlightedTexts(tester), ['塔']);
    });

    testWidgets('空章和空作品显示清晰的空状态文案', (tester) async {
      await _pumpReading(
        tester,
        const ReadingSessionData(
          projectTitle: '空作品',
          initialSceneId: '',
          documents: [],
        ),
      );
      expect(find.text('当前作品暂无章节。'), findsOneWidget);

      await _pumpReading(
        tester,
        const ReadingSessionData(
          projectTitle: '空作品',
          initialSceneId: 'scene-01',
          documents: [
            ReadingSceneDocument(
              sceneId: 'scene-01',
              locationLabel: '第 1 章 · 空章',
              text: '   ',
            ),
          ],
        ),
      );
      expect(find.text('当前章节正文为空。'), findsOneWidget);
    });

    testWidgets('翻页与切章后正文滚动归零，边界提示不重置滚动位置', (tester) async {
      final longText = '甲' * 880;
      await _pumpReading(
        tester,
        ReadingSessionData(
          projectTitle: '夜航',
          initialSceneId: 'scene-01',
          documents: [
            ReadingSceneDocument(
              sceneId: 'scene-01',
              locationLabel: '第 1 章 · 雨夜',
              text: longText,
            ),
            ReadingSceneDocument(
              sceneId: 'scene-02',
              locationLabel: '第 2 章 · 黎明',
              text: longText,
            ),
          ],
        ),
        size: const Size(560, 360),
      );

      ScrollableState scrollable() => tester.state<ScrollableState>(
        find.descendant(
          of: find.byKey(ReadingModePage.pageBodyKey),
          matching: find.byType(Scrollable),
        ),
      );
      Future<void> scrollDown() async {
        await tester.drag(
          find.byKey(ReadingModePage.pageBodyKey),
          const Offset(0, -180),
        );
        await tester.pumpAndSettle();
      }

      String indicatorText() => tester
          .widget<Text>(find.byKey(ReadingModePage.pageIndicatorKey))
          .data!;

      expect(indicatorText(), '第 1 / 4 页');
      expect(scrollable().position.pixels, 0);

      await scrollDown();
      expect(scrollable().position.pixels, greaterThan(0));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text('已到第一章起点 · 再向前翻页无效'), findsOneWidget);
      expect(scrollable().position.pixels, greaterThan(0));

      await tester.tap(find.byKey(ReadingModePage.nextHotzoneKey));
      await tester.pumpAndSettle();
      expect(indicatorText(), '第 2 / 4 页');
      expect(scrollable().position.pixels, closeTo(0, 0.01));

      await scrollDown();
      expect(scrollable().position.pixels, greaterThan(0));
      await tester.tap(find.byKey(ReadingModePage.nextHotzoneKey));
      await tester.pumpAndSettle();
      expect(indicatorText(), '第 3 / 4 页');
      expect(scrollable().position.pixels, closeTo(0, 0.01));

      await tester.tap(find.byKey(ReadingModePage.nextHotzoneKey));
      await tester.pumpAndSettle();
      expect(indicatorText(), '第 4 / 4 页');
      await scrollDown();
      expect(scrollable().position.pixels, greaterThan(0));

      await tester.tap(find.byKey(ReadingModePage.nextHotzoneKey));
      await tester.pumpAndSettle();
      expect(find.text('夜航 · 第 2 章 · 黎明'), findsOneWidget);
      expect(indicatorText(), '第 1 / 4 页');
      expect(scrollable().position.pixels, closeTo(0, 0.01));
      expect(tester.takeException(), isNull);
    });
  });
}

class _SearchInvocation {
  const _SearchInvocation({
    required this.query,
    required this.characterFilter,
    required this.chapterRangeStart,
    required this.chapterRangeEnd,
    required this.page,
    required this.pageSize,
    required this.sortOrder,
  });

  final String query;
  final String? characterFilter;
  final int? chapterRangeStart;
  final int? chapterRangeEnd;
  final int page;
  final int pageSize;
  final FulltextSortOrder sortOrder;
}

class _FakeFulltextSearchService extends FulltextSearchService {
  _FakeFulltextSearchService(Database db) : super.authoring(db: db);

  final invocations = <_SearchInvocation>[];
  final pending = <Completer<FulltextSearchResultSet>>[];
  List<FulltextResultRow> rows = const [];
  Object? errorToThrow;
  bool holdNext = false;

  @override
  Future<FulltextSearchResultSet> search({
    required String projectId,
    required String query,
    String? characterFilter,
    int? chapterRangeStart,
    int? chapterRangeEnd,
    int page = 0,
    int? pageSize,
    FulltextSortOrder sortOrder = FulltextSortOrder.relevance,
  }) {
    invocations.add(
      _SearchInvocation(
        query: query,
        characterFilter: characterFilter,
        chapterRangeStart: chapterRangeStart,
        chapterRangeEnd: chapterRangeEnd,
        page: page,
        pageSize: pageSize ?? 20,
        sortOrder: sortOrder,
      ),
    );
    final error = errorToThrow;
    if (error != null) {
      return Future<FulltextSearchResultSet>.error(error);
    }
    if (holdNext) {
      holdNext = false;
      final completer = Completer<FulltextSearchResultSet>();
      pending.add(completer);
      return completer.future;
    }
    return Future.value(
      FulltextSearchResultSet(
        rows: rows,
        totalCount: rows.length,
        page: page,
        pageSize: pageSize ?? 20,
      ),
    );
  }
}

ServiceRegistry _createRegistry({FulltextSearchService? searchService}) {
  final registry = createTestRegistry();
  if (searchService != null) {
    registry.registerSingleton<FulltextSearchService>(searchService);
  }
  return registry;
}

FulltextResultRow _resultRow({
  int chapterIndex = 1,
  String chapterTitle = '第 1 章',
  String sceneId = 'scene-1',
  String sceneTitle = '第一场',
  String characterNames = '',
  String snippet = '',
  double score = 0.5,
}) {
  return FulltextResultRow(
    projectId: 'proj-1',
    chapterIndex: chapterIndex,
    chapterTitle: chapterTitle,
    sceneId: sceneId,
    sceneTitle: sceneTitle,
    characterNames: characterNames,
    snippet: snippet,
    score: score,
  );
}

Future<void> _pumpSearchPage(
  WidgetTester tester,
  ServiceRegistry registry, {
  ThemeData? theme,
  Size size = const Size(1000, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [serviceRegistryProvider.overrideWithValue(registry)],
      child: MaterialApp(
        theme: theme ?? AppTheme.light(),
        home: const FulltextSearchPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpReading(
  WidgetTester tester,
  ReadingSessionData session, {
  ThemeData? theme,
  Size size = const Size(1200, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: theme ?? AppTheme.light(),
        home: ReadingModePage(session: session),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

List<String> _highlightedTexts(WidgetTester tester) {
  final text = tester.widget<Text>(find.byKey(ReadingModePage.contentTextKey));
  final results = <String>[];
  void visit(InlineSpan span) {
    if (span is TextSpan) {
      final style = span.style;
      if (style != null && style.backgroundColor != null && span.text != null) {
        results.add(span.text!);
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child);
      }
    }
  }

  final root = text.textSpan;
  if (root != null) {
    visit(root);
  } else if (text.data != null) {
    visit(TextSpan(text: text.data));
  }
  return results;
}

double _contrastRatio(Color first, Color second) {
  final a = first.computeLuminance() + 0.05;
  final b = second.computeLuminance() + 0.05;
  return a > b ? a / b : b / a;
}

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/infrastructure_registrations.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/events/app_event_bus.dart';
import 'package:novel_writer/app/state/app_authoring_storage_io_support.dart';
import 'package:novel_writer/app/state/app_draft_storage_io.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_workspace_storage.dart';
import 'package:novel_writer/app/state/app_workspace_storage_io.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/fulltext_search_service.dart';
import 'package:novel_writer/app/state/fulltext_search_storage.dart';
import 'package:novel_writer/app/state/sqlite_write_coordinator.dart';
import 'package:novel_writer/features/search/presentation/fulltext_search_page.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../test/test_support/authoring_search_fixture.dart';

const _projectId = 'search-stress';

void main() {
  late Database db;
  late FulltextSearchService search;

  setUp(() {
    db = openSearchFixtureDatabase();
    addTearDown(db.dispose);
    search = FulltextSearchService.authoring(db: db);
  });

  test('SEARCH-01 a saved manuscript is visible to full-text search', () async {
    final directory = await Directory.systemTemp.createTemp('n0vel-search-');
    addTearDown(() => directory.delete(recursive: true));
    final dbPath = '${directory.path}/authoring.db';
    final registry = ServiceRegistry();
    addTearDown(registry.disposeAll);
    registerInfrastructureServices(registry);
    registry.registerSingleton<Database>(openAuthoringDatabase(dbPath));
    final eventBus = registry.resolve<AppEventBus>();
    final workspace = AppWorkspaceStore(
      storage: SqliteAppWorkspaceStorage(dbPath: dbPath),
      eventBus: eventBus,
    );
    registry.registerSingleton(workspace);
    workspace.createProject(projectId: _projectId, projectName: '全文搜索压测');
    workspace.renameCurrentScene('河岸');
    workspace.updateCurrentSceneChapterLabel('第 12 章 / 场景 03');
    final character = workspace.createCharacter();
    workspace.updateCharacter(characterId: character.id, name: '林岚');
    workspace.setCharacterSceneLinked(
      characterId: character.id,
      sceneId: workspace.currentProject.sceneId,
      linked: true,
    );
    await workspace.flushPersistence();
    final storage = SqliteAppDraftStorage(dbPath: dbPath);
    final draft = AppDraftStore(
      storage: storage,
      workspaceStore: workspace,
      eventBus: eventBus,
    );
    registry.registerSingleton(draft);

    const text = 'The lantern beside the river stayed lit.';
    await draft.updateTextAndPersist(text);
    final saved = await storage.load(projectId: workspace.currentSceneScopeId);
    expect(
      saved?['text'],
      text,
      reason: 'The normal draft save reached SQLite.',
    );

    final container = ProviderContainer(
      overrides: [serviceRegistryProvider.overrideWithValue(registry)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(fulltextSearchProvider.notifier);
    notifier.updateQuery('lantern');
    await notifier.search();
    final state = container.read(fulltextSearchProvider);

    expect(state.error, isNull);
    expect(
      state.results?.rows.map((row) => row.sceneId),
      [workspace.currentProject.sceneId],
      reason:
          'Saving through the app should index the scene without a manual step.',
    );
    final hit = state.results!.rows.single;
    expect(hit.chapterIndex, 12);
    expect(hit.chapterTitle, '第 12 章');
    expect(hit.sceneTitle, '河岸');
    expect(hit.characterNames, '林岚');

    notifier.updateCharacterFilter('林岚');
    await draft.updateTextAndPersist('The lighthouse stood on the shore.');
    await notifier.search();
    expect(container.read(fulltextSearchProvider).results?.totalCount, 0);
    notifier.updateQuery('lighthouse');
    await notifier.search();
    expect(container.read(fulltextSearchProvider).results?.totalCount, 1);
  });

  test('SEARCH-02 Chinese search pages cover all 45 scenes once', () async {
    for (var chapter = 1; chapter <= 45; chapter++) {
      seedSearchScene(db, _projectId, chapter, '夜深了窗边的灯还亮着。');
    }

    final pages = await Future.wait([
      for (var page = 0; page < 3; page++)
        search.search(projectId: _projectId, query: '窗边', page: page),
    ]);
    expect(pages.map((page) => page.totalCount), [45, 45, 45]);
    expect(pages.map((page) => page.rows.length), [20, 20, 5]);
    expect(
      {for (final page in pages) ...page.rows.map((row) => row.sceneId)}.length,
      45,
    );
  });

  test(
    'SEARCH-03 combined Chinese matches obey one page limit and count',
    () async {
      for (var chapter = 1; chapter <= 11; chapter++) {
        seedSearchScene(
          db,
          _projectId,
          chapter,
          chapter <= 2 ? '窗 边' : '夜深了窗边的灯还亮着。',
        );
      }
      final page = await search.search(
        projectId: _projectId,
        query: '窗边',
        pageSize: 5,
      );
      expect(
        (rows: page.rows.length, total: page.totalCount),
        (rows: 5, total: 11),
      );
    },
  );

  test('SEARCH-04 a blank search clears the previous hit list', () async {
    seedSearchScene(db, _projectId, 1, 'The lantern stayed lit.');
    final workspace = AppWorkspaceStore(storage: InMemoryAppWorkspaceStorage());
    addTearDown(workspace.dispose);
    workspace.createProject(projectId: _projectId);
    await workspace.flushPersistence();
    final registry = ServiceRegistry()
      ..registerSingleton(workspace, owned: false)
      ..registerSingleton(search);
    addTearDown(registry.disposeAll);
    final container = ProviderContainer(
      overrides: [serviceRegistryProvider.overrideWithValue(registry)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(fulltextSearchProvider.notifier);
    notifier.updateQuery('lantern');
    await notifier.search();
    expect(container.read(fulltextSearchProvider).results?.totalCount, 1);

    final release = Completer<void>();
    final occupied = SqliteWriteCoordinator.forDatabase(
      db,
    ).synchronized((_) => release.future);
    final pendingSearch = notifier.search();
    notifier.updateQuery('  ');
    await notifier.search();
    release.complete();
    await occupied;
    await pendingSearch;
    final state = container.read(fulltextSearchProvider);
    expect(state.isLoading, isFalse);
    expect(state.error, isNull);
    expect(
      state.results?.rows.map((row) => row.sceneId) ?? const <String>[],
      isEmpty,
      reason: 'The result area should no longer show hits for the old query.',
    );

    notifier.updateQuery('lantern');
    final oldProjectSearch = notifier.search();
    workspace.createProject(projectId: 'second-project');
    await oldProjectSearch;
    final switched = container.read(fulltextSearchProvider);
    expect(switched.results, isNull);
    expect(switched.isLoading, isFalse);
    expect(switched.error, isNull);
  });

  test('SEARCH-05 the seventeenth keyword is handled visibly', () async {
    seedSearchScene(db, _projectId, 1, 'There was a lantern in the house.');
    final firstTerms = List.generate(
      16,
      (index) => 'absentword$index',
    ).join(' ');
    final control = await search.search(
      projectId: _projectId,
      query: 'lantern $firstTerms',
    );
    expect(control.totalCount, 1);
    final result = await search.search(
      projectId: _projectId,
      query: '$firstTerms lantern',
    );
    expect(
      result.totalCount,
      1,
      reason: 'All submitted terms are part of the search.',
    );
  });

  test('SEARCH-06 chapter sort applies before splitting into pages', () async {
    for (var chapter = 1; chapter <= 24; chapter++) {
      seedSearchScene(
        db,
        _projectId,
        chapter,
        chapter >= 21
            ? 'lantern ${List.filled(90, 'river').join(' ')}'
            : 'lantern',
      );
    }
    final result = await search.search(
      projectId: _projectId,
      query: 'lantern',
      pageSize: 4,
      sortOrder: FulltextSortOrder.chapterDesc,
    );
    expect(result.totalCount, 24);
    expect(result.rows.map((row) => row.chapterIndex), [24, 23, 22, 21]);
  });

  test(
    'SEARCH-07 an overlapping rebuild keeps complete results visible',
    () async {
      for (var chapter = 1; chapter <= 32; chapter++) {
        seedSearchScene(db, _projectId, chapter, 'The lantern stayed lit.');
      }
      Future<FulltextSearchResultSet> query() =>
          search.search(projectId: _projectId, query: 'lantern');

      final before = await query();
      db.execute('UPDATE draft_documents SET text_body = ?', [
        'The lantern still lights the shore.',
      ]);
      final rebuilding = query();
      final during = await query();
      expect((await rebuilding).totalCount, 32);
      final after = await query();
      expect(
        (
          before: before.totalCount,
          during: during.totalCount,
          after: after.totalCount,
        ),
        (before: 32, during: 32, after: 32),
      );
    },
  );
}

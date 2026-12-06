import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/navigation/route_registration.dart';
import 'package:novel_writer/app/state/app_draft_storage.dart';
import 'package:novel_writer/app/state/app_draft_storage_io.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_workspace_storage_io.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/cached_project_storage.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/import_export/data/external_document_importer.dart';
import 'package:novel_writer/features/import_export/data/local_file_picker.dart';
import 'package:novel_writer/features/import_export/data/markdown_zip_exporter.dart';
import 'package:novel_writer/features/import_export/data/standard_format_models.dart';
import 'package:novel_writer/features/import_export/presentation/project_import_export_page.dart';

import '../../test/test_support/test_registry.dart';

class _BufferedDraftStorage extends CachedProjectStorage
    implements AppDraftStorage {
  _BufferedDraftStorage(super.delegate);
}

class _PausedSqliteDraftStorage extends SqliteAppDraftStorage {
  _PausedSqliteDraftStorage(String dbPath, this.pauseText)
    : super(dbPath: dbPath);

  final String pauseText;
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<void> save(
    Map<String, Object?> data, {
    required String projectId,
  }) async {
    if (data['text'] == pauseText) {
      started.complete();
      await release.future;
    }
    await super.save(data, projectId: projectId);
  }
}

class _PausedSqliteDraftRead extends SqliteAppDraftStorage {
  _PausedSqliteDraftRead(String dbPath, this.pausedScope)
    : super(dbPath: dbPath);

  final String pausedScope;
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<Map<String, Object?>?> load({required String projectId}) async {
    if (projectId == pausedScope && !started.isCompleted) {
      started.complete();
      await release.future;
    }
    return super.load(projectId: projectId);
  }
}

({AppWorkspaceStore workspace, AppDraftStore draft, SqliteAppDraftStorage disk})
_openWorkspace(String dbPath, {SqliteAppDraftStorage? draftStorage}) {
  final workspace = AppWorkspaceStore(
    storage: SqliteAppWorkspaceStorage(dbPath: dbPath),
  );
  final disk = draftStorage ?? SqliteAppDraftStorage(dbPath: dbPath);
  final draft = AppDraftStore(
    workspaceStore: workspace,
    storage: _BufferedDraftStorage(disk),
  );
  addTearDown(workspace.dispose);
  addTearDown(draft.dispose);
  return (workspace: workspace, draft: draft, disk: disk);
}

void main() {
  late Directory scratch;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('n0vel_import_stress_');
    addTearDown(() => scratch.deleteSync(recursive: true));
  });

  testWidgets('IMPORT-01 import warns when a selected archive is truncated', (
    tester,
  ) async {
    registerAppRoutes();
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);

    final good = File('${scratch.path}/秋雨.md')
      ..writeAsStringSync('# 第一章 秋雨\n\n雨停了。\n');
    const brokenName = '未传完的稿包.zip';
    final broken = File('${scratch.path}/$brokenName')
      ..writeAsBytesSync([0x50, 0x4b, 0x03, 0x04]);
    debugLocalFilePickerOverride = ({required bool pickFolder}) async => [
      good.path,
      broken.path,
    ];
    addTearDown(() => debugLocalFilePickerOverride = null);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [serviceRegistryProvider.overrideWithValue(registry)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const ProjectImportExportPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('external-import-pick-files')),
    );
    await tester.pumpAndSettle();
    final mentionsArchive = find
        .textContaining(brokenName)
        .evaluate()
        .isNotEmpty;
    final confirm = find.byKey(
      const ValueKey<String>('external-import-confirm-button'),
    );
    if (!mentionsArchive && confirm.evaluate().isNotEmpty) {
      await tester.tap(confirm);
      await tester.pumpAndSettle();
    }
    final workspace = registry.resolve<AppWorkspaceStore>();
    expect(
      mentionsArchive || find.textContaining(brokenName).evaluate().isNotEmpty,
      isTrue,
      reason:
          'The picker selected both files. Preview or completion must name the '
          'unreadable archive. Imported projects: '
          '${workspace.projects.map((project) => project.title).toList()}; '
          'current chapters: ${workspace.scenes.map((scene) => scene.title).toList()}; '
          'success notices: ${find.textContaining("已导入").evaluate().length}.',
    );
    expect(confirm, findsOneWidget);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(workspace.scenes.single.title, '第一章 秋雨');
    expect(find.textContaining('有 1 个文件未能读取，未导入。'), findsOneWidget);
  });

  test(
    'IMPORT-02 Markdown ZIP re-import retains prose before ordinary headings',
    () async {
      const original = '江面先响了一声。\n\n## 人物\n\n堤上走来两个人。\n\n## 正文\n\n灯重新亮了。';
      final source = _openWorkspace('${scratch.path}/source.db');
      source.workspace.createProject(projectName: '江灯');
      source.workspace.createScene('第一章 听潮', chapterLabel: '第 1 章');
      source.draft.updateText(original);
      await source.draft.flushPersistence();
      final zip = await exportProjectAsMarkdownZip(
        workspaceStore: source.workspace,
        draftStore: source.draft,
        outputDirectory: scratch,
      );
      expect(zip.chapterCount, 1);

      final plan = await prepareExternalImportFromPaths([zip.zipPath]);
      final target = _openWorkspace('${scratch.path}/target.db');
      final imported = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: target.workspace,
        draftStore: target.draft,
      );
      final chapter = target.workspace.scenes.single;
      final text = await target.disk.load(
        projectId: '${imported.project.id}::${chapter.id}',
      );
      expect(
        (
          title: chapter.title,
          body: text?['text'],
          characters: imported.characterCount,
        ),
        (title: '第一章 听潮', body: original, characters: 0),
        reason:
            'A chapter exported by the app should stay a chapter on re-import.',
      );
    },
  );

  test(
    'IMPORT-03 switching projects during import never redirects later chapters',
    () async {
      const first = '风把灯吹灭。';
      const second = '港口慢慢亮起来。';
      final file = File('${scratch.path}/导入稿.md')
        ..writeAsStringSync('# 第一章 灯灭\n\n$first\n\n# 第二章 灯亮\n\n$second\n');
      final plan = await prepareExternalImportFromPaths([file.path]);
      final dbPath = '${scratch.path}/authoring.db';
      final paused = _PausedSqliteDraftStorage(dbPath, first);
      final target = _openWorkspace(dbPath, draftStorage: paused);
      final existing = target.workspace.createProject(projectName: '已有作品');
      target.workspace.createScene('原有章节');
      target.draft.updateText('已有正文。');
      await target.draft.flushPersistence();

      final pending = applyExternalImportPlan(
        plan: plan,
        workspaceStore: target.workspace,
        draftStore: target.draft,
      );
      await paused.started.future;
      target.workspace.openProject(existing.id);
      paused.release.complete();
      final result = await pending;
      expect(result.chapterCount, 2);
      expect(target.workspace.currentProjectId, existing.id);

      final existingScene = target.workspace.scenes.single;
      expect(existingScene.title, '原有章节');
      expect(
        (await target.disk.load(
          projectId: '${existing.id}::${existingScene.id}',
        ))?['text'],
        '已有正文。',
      );
      target.workspace.openProject(result.project.id);
      expect(
        target.workspace.scenes.map((scene) => scene.title),
        orderedEquals(['第一章 灯灭', '第二章 灯亮']),
        reason: 'The two chapters belong to the new project.',
      );
      final importedBodies = [
        for (final scene in target.workspace.scenes)
          (await target.disk.load(
            projectId: '${result.project.id}::${scene.id}',
          ))?['text'],
      ];
      expect(importedBodies, orderedEquals([first, second]));
    },
  );

  test(
    'IMPORT-04 single-file export keeps the selected project after a switch',
    () async {
      final dbPath = '${scratch.path}/authoring.db';
      final workspace = AppWorkspaceStore(
        storage: SqliteAppWorkspaceStorage(dbPath: dbPath),
      );
      addTearDown(workspace.dispose);
      final original = workspace.createProject(projectName: '作品甲');
      workspace.createScene('第一章');
      final pausedScope = workspace.currentSceneScopeId;
      workspace.createScene('第二章');
      final originalCharacter = workspace.createCharacter();
      workspace.updateCharacter(
        characterId: originalCharacter.id,
        name: '甲的人物',
      );
      final originalSetting = workspace.createWorldNode()!;
      workspace.updateWorldNode(nodeId: originalSetting.id, title: '甲的地点');
      final other = workspace.createProject(projectName: '作品乙');
      final otherCharacter = workspace.createCharacter();
      workspace.updateCharacter(characterId: otherCharacter.id, name: '乙的人物');
      final otherSetting = workspace.createWorldNode()!;
      workspace.updateWorldNode(nodeId: otherSetting.id, title: '乙的地点');
      workspace.openProject(original.id);
      expect(workspace.currentSceneScopeId, isNot(pausedScope));
      await workspace.flushPersistence();

      final storage = _PausedSqliteDraftRead(dbPath, pausedScope);
      await storage.save({'text': '甲的正文。'}, projectId: pausedScope);
      final draft = AppDraftStore(storage: storage, workspaceStore: workspace);
      addTearDown(draft.dispose);
      final pending = exportProjectAsSingleFile(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: scratch,
        format: StandardExportFormat.json,
        mode: StandardExportMode.fullProject,
      );
      await storage.started.future;
      workspace.openProject(other.id);
      storage.release.complete();

      final file = await pending;
      await workspace.flushPersistence();
      final exported =
          jsonDecode(await file.readAsString()) as Map<String, Object?>;
      expect((exported['project'] as Map<String, Object?>)['id'], original.id);
      expect(exported['draft'], contains('甲的正文。'));
      final characters = exported['characters'] as List<Object?>;
      expect(
        characters.map((entry) => (entry as Map<String, Object?>)['name']),
        ['甲的人物'],
      );
      final settings = exported['worldNodes'] as List<Object?>;
      expect(
        settings.map((entry) => (entry as Map<String, Object?>)['title']),
        ['甲的地点'],
      );
    },
  );

  test(
    'IMPORT-00 64 same-titled chapters with empty and long Unicode bodies round-trip',
    () async {
      const chapterCount = 64;
      final source = _openWorkspace('${scratch.path}/source.db');
      source.workspace.createProject(projectName: '重名章节 👩🏽‍🚀');
      final bodies = [
        '',
        for (var index = 1; index < chapterCount - 1; index++)
          '第 $index 段正文。👩🏽‍🚀𠮷 e\u0301。',
        List.filled(30000, '回潮🌊').join(),
      ];
      for (final body in bodies) {
        source.workspace.createScene('同名的章节');
        source.draft.updateText(body);
        await source.draft.flushPersistence();
      }

      final zip = await exportProjectAsMarkdownZip(
        workspaceStore: source.workspace,
        draftStore: source.draft,
        outputDirectory: scratch,
      );
      expect(zip.chapterCount, chapterCount);

      final plan = await prepareExternalImportFromPaths([zip.zipPath]);
      final target = _openWorkspace('${scratch.path}/target.db');
      final imported = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: target.workspace,
        draftStore: target.draft,
      );
      expect(imported.chapterCount, chapterCount);
      expect(
        target.workspace.scenes.map((scene) => scene.title),
        everyElement('同名的章节'),
      );
      final written = [
        for (final scene in target.workspace.scenes)
          (await target.disk.load(
            projectId: '${imported.project.id}::${scene.id}',
          ))?['text'],
      ];
      expect(written, orderedEquals(bodies));
    },
  );
}

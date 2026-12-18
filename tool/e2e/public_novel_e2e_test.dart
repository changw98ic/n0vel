import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/navigation/route_registration.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/import_export/data/external_document_importer.dart';
import 'package:novel_writer/features/import_export/data/local_file_picker.dart';
import 'package:novel_writer/features/import_export/presentation/project_import_export_page.dart';

import '../../test/test_support/test_registry.dart';

class _PublicNovelSource {
  const _PublicNovelSource({
    required this.id,
    required this.title,
    required this.paths,
    required this.expectedChapters,
    required this.expectedCharacters,
    required this.expectedWorldNodes,
    required this.expectedOutlineItems,
  });

  final String id;
  final String title;
  final List<String> paths;
  final int expectedChapters;
  final int expectedCharacters;
  final int expectedWorldNodes;
  final int expectedOutlineItems;
}

void main() {
  tearDown(() {
    debugLocalFilePickerOverride = null;
    debugExportDirectoryPickerOverride = null;
  });

  final root = Platform.environment['N0VEL_PUBLIC_E2E_ROOT']?.trim() ?? '';
  if (root.isEmpty) {
    test(
      'public novel e2e requires N0VEL_PUBLIC_E2E_ROOT',
      () {},
      skip: '设置 N0VEL_PUBLIC_E2E_ROOT 后运行公开小说全流程测试',
    );
    return;
  }

  final sources = [
    _PublicNovelSource(
      id: 'xiyouji',
      title: '西遊記',
      paths: ['$root/downloads/xiyouji_pg23962.txt'],
      expectedChapters: 101,
      expectedCharacters: 0,
      expectedWorldNodes: 0,
      expectedOutlineItems: 0,
    ),
    _PublicNovelSource(
      id: 'sanguo',
      title: '三國志演義',
      paths: ['$root/downloads/sanguo_pg23950.txt'],
      expectedChapters: 121,
      expectedCharacters: 0,
      expectedWorldNodes: 0,
      expectedOutlineItems: 0,
    ),
    _PublicNovelSource(
      id: 'pride',
      title: 'Pride and Prejudice',
      paths: ['$root/downloads/pride_and_prejudice_pg1342.txt'],
      expectedChapters: 62,
      expectedCharacters: 0,
      expectedWorldNodes: 0,
      expectedOutlineItems: 0,
    ),
    _PublicNovelSource(
      id: 'office-drama',
      title: 'Office Drama',
      paths: [
        '$root/work/scribe/novel-scribe-datasets-main/office-drama/content',
      ],
      expectedChapters: 24,
      expectedCharacters: 11,
      expectedWorldNodes: 2,
      expectedOutlineItems: 0,
    ),
    _PublicNovelSource(
      id: 'hamlet',
      title: 'Hamlet',
      paths: [
        '$root/work/scribe/novel-scribe-datasets-main/shakespeare/hamlet/content',
      ],
      expectedChapters: 20,
      expectedCharacters: 35,
      expectedWorldNodes: 0,
      expectedOutlineItems: 0,
    ),
    _PublicNovelSource(
      id: 'ai-novel-lab',
      title: '大厂重生：我用代码征服世界',
      paths: [
        '$root/work/xindoo_ditto/ai-novel-lab-master/chapters',
        '$root/work/xindoo_ditto/ai-novel-lab-master/章节大纲.md',
      ],
      expectedChapters: 101,
      expectedCharacters: 0,
      expectedWorldNodes: 0,
      expectedOutlineItems: 1,
    ),
  ];

  for (final source in sources) {
    testWidgets(
      'public novel e2e: ${source.id}',
      (tester) async {
        final missing = source.paths
            .where(
              (path) =>
                  !FileSystemEntity.isFileSync(path) &&
                  !Directory(path).existsSync(),
            )
            .toList();
        if (missing.isNotEmpty) {
          fail('公开资料缺失 ${source.id}: $missing');
        }
        registerAppRoutes();
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_public_export_${source.id}_',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        debugLocalFilePickerOverride = ({required bool pickFolder}) async =>
            source.paths;
        debugExportDirectoryPickerOverride = () async => exportDir.path;

        final registry = createTestRegistry();
        addTearDown(registry.disposeAll);
        final workspace = registry.resolve<AppWorkspaceStore>();
        final draft = registry.resolve<AppDraftStore>();
        final projectsBeforeImport = workspace.projects.length;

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
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.text('导入预览与分类确认'), findsOneWidget);

        final titleField = find.byKey(
          const ValueKey<String>('external-import-title-field'),
        );
        await tester.enterText(titleField, source.title);
        await tester.pump();

        final expectedSummary =
            '将导入：${source.expectedChapters} 章正文 · '
            '${source.expectedOutlineItems} 份大纲/细纲 · '
            '${source.expectedCharacters} 份人物设定 · '
            '${source.expectedWorldNodes} 份设定资料';
        expect(find.text(expectedSummary), findsOneWidget);
        final finalCharacterText = tester
            .widget<Text>(
              find.byKey(
                const ValueKey<String>('external-import-final-character-count'),
              ),
            )
            .data!;
        expect(
          finalCharacterText,
          contains('最终人物卡：${source.expectedCharacters} 张'),
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('external-import-confirm-button')),
        );
        await tester.pump();
        await tester.pumpAndSettle();
        expect(workspace.projects.length, projectsBeforeImport + 1);

        final project = workspace.currentProjectOrNull!;
        expect(project.title, source.title);
        expect(workspace.scenes.length, source.expectedChapters);
        expect(workspace.characters.length, source.expectedCharacters);
        expect(workspace.worldNodes.length, source.expectedWorldNodes);
        await _verifyRecognition(
          source,
          workspace,
          draft,
          projectId: project.id,
          projectSummary: project.summary,
        );

        final firstScene = workspace.scenes.first;
        expect(project.sceneId, firstScene.id);
        final marker = '[E2E修订:${source.id}]';
        final modifiedTitle = '${firstScene.title}（E2E修订）';
        final modifiedSummary = '${source.id} 修订后的第一章摘要';
        final originalBody = await draft.readTextForScope(
          '${project.id}::${firstScene.id}',
        );
        final modifiedBody = '${originalBody.trimRight()}\n\n$marker';
        workspace.renameCurrentScene(modifiedTitle);
        workspace.updateCurrentSceneSummary(modifiedSummary);
        await draft.updateTextAndPersist(modifiedBody);
        expect(
          await draft.readTextForScope('${project.id}::${firstScene.id}'),
          contains(marker),
        );

        String? modifiedCharacterName;
        if (workspace.characters.isNotEmpty) {
          final character = workspace.characters.first;
          modifiedCharacterName = '${character.name}（E2E修订）';
          workspace.updateCharacter(
            characterId: character.id,
            name: modifiedCharacterName,
            role: 'E2E修订角色',
            need: 'E2E修订需求',
            note: 'E2E修订备注',
            summary: 'E2E修订人物摘要',
          );
        }

        String? modifiedWorldTitle;
        if (workspace.worldNodes.isNotEmpty) {
          final node = workspace.worldNodes.first;
          modifiedWorldTitle = '${node.title}（E2E修订）';
          workspace.updateWorldNode(
            nodeId: node.id,
            title: modifiedWorldTitle,
            location: 'E2E修订地点',
            detail: 'E2E修订设定详情',
            summary: 'E2E修订设定摘要',
            ruleSummary: 'E2E修订规则',
          );
        }
        await draft.flushPersistence();
        await workspace.flushPersistence();

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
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
        await tester.enterText(
          find.byKey(ProjectImportExportPage.exportOutputDirectoryFieldKey),
          exportDir.path,
        );
        await tester.pump();
        await tester.tap(
          find.byKey(ProjectImportExportPage.exportZipButtonKey),
        );
        await tester.pump();
        await tester.pumpAndSettle();
        final statusText = tester
            .widget<Text>(find.byKey(ProjectImportExportPage.statusMessageKey))
            .data!;
        expect(statusText, contains('已导出《${source.title}》压缩包'));
        expect(
          statusText,
          contains('（${source.expectedChapters} 章、共'),
          reason: statusText,
        );

        final zipFiles = exportDir
            .listSync()
            .whereType<File>()
            .where((file) => file.path.endsWith('.zip'))
            .toList();
        expect(zipFiles, hasLength(1), reason: statusText);
        final zipPath = zipFiles.single.path;

        final verifyRegistry = createTestRegistry();
        addTearDown(verifyRegistry.disposeAll);
        final verifyWorkspace = verifyRegistry.resolve<AppWorkspaceStore>();
        final verifyDraft = verifyRegistry.resolve<AppDraftStore>();
        final reimportPlan = await prepareExternalImportFromPaths([zipPath]);
        await applyExternalImportPlan(
          plan: reimportPlan,
          workspaceStore: verifyWorkspace,
          draftStore: verifyDraft,
        );
        expect(verifyWorkspace.currentProjectOrNull!.title, source.title);
        expect(verifyWorkspace.scenes.length, source.expectedChapters);
        expect(verifyWorkspace.characters.length, source.expectedCharacters);
        expect(verifyWorkspace.worldNodes.length, source.expectedWorldNodes);
        final restoredFirst = verifyWorkspace.scenes.first;
        expect(restoredFirst.title, modifiedTitle);
        expect(restoredFirst.summary, modifiedSummary);
        final restoredBody = await verifyDraft.readTextForScope(
          '${verifyWorkspace.currentProjectId}::${restoredFirst.id}',
        );
        expect(restoredBody, contains(marker));
        if (modifiedCharacterName != null) {
          final restoredCharacter = verifyWorkspace.characters.singleWhere(
            (character) => character.name == modifiedCharacterName,
          );
          expect(restoredCharacter.role, 'E2E修订角色');
          expect(restoredCharacter.need, 'E2E修订需求');
          expect(restoredCharacter.note, 'E2E修订备注');
          expect(restoredCharacter.summary, 'E2E修订人物摘要');
        }
        if (modifiedWorldTitle != null) {
          final restoredWorld = verifyWorkspace.worldNodes.singleWhere(
            (node) => node.title == modifiedWorldTitle,
          );
          expect(restoredWorld.summary, contains('E2E修订设定摘要'));
          expect(restoredWorld.detail, contains('E2E修订设定详情'));
          expect(restoredWorld.ruleSummary, contains('E2E修订规则'));
        }

        // ignore: avoid_print
        print(
          'PUBLIC_E2E ${source.id}: chapters=${workspace.scenes.length} '
          'characters=${workspace.characters.length} '
          'worldNodes=${workspace.worldNodes.length} '
          'zipBytes=${File(zipPath).lengthSync()} restored=ok',
        );
      },
      timeout: const Timeout(Duration(minutes: 5)),
    );
  }
}

Future<void> _verifyRecognition(
  _PublicNovelSource source,
  AppWorkspaceStore workspace,
  AppDraftStore draft, {
  required String projectId,
  required String projectSummary,
}) async {
  final sceneTitles = workspace.scenes.map((scene) => scene.title).toList();
  Future<String> bodyAt(int index) =>
      draft.readTextForScope('$projectId::${workspace.scenes[index].id}');
  switch (source.id) {
    case 'xiyouji':
      expect(sceneTitles.first, '序言');
      expect(sceneTitles[1], startsWith('第一回'));
      final chapter83 = workspace.scenes.singleWhere(
        (scene) => scene.title.startsWith('第八三回'),
      );
      expect(chapter83.chapterLabel, '第 83 章');
      expect(sceneTitles.last, startsWith('第一〇〇回'));
      expect(workspace.scenes.last.chapterLabel, '第 100 章');
      expect((await bodyAt(1)).trim(), isNotEmpty);
    case 'sanguo':
      expect(sceneTitles.first, '序言');
      expect(sceneTitles[1], startsWith('第一回：'));
      expect(sceneTitles[100], startsWith('第一○○回：'));
      expect(workspace.scenes[100].chapterLabel, '第 100 章');
      expect(sceneTitles.last, startsWith('第一二○回：'));
      expect(workspace.scenes.last.chapterLabel, '第 120 章');
      expect((await bodyAt(1)).trim(), isNotEmpty);
    case 'pride':
      expect(sceneTitles.first, '序言');
      expect(sceneTitles[1], 'Chapter I.]');
      expect(workspace.scenes[1].chapterLabel, '第 1 章');
      expect(sceneTitles.last, 'CHAPTER LXI.');
      expect(workspace.scenes.last.chapterLabel, '第 61 章');
      expect((await bodyAt(1)).trim(), isNotEmpty);
    case 'office-drama':
      expect(sceneTitles.first, 'All-Hands');
      expect(sceneTitles, contains('Q4'));
      expect(await bodyAt(0), contains('See Yi Oh announces a 15% cut'));
      expect(
        workspace.characters.map((character) => character.name).toSet(),
        containsAll(['Ms Ann Jee Nier', 'Opus', 'GPT-6.7']),
      );
      expect(workspace.worldNodes.map((node) => node.title).toSet(), {
        'Polsia',
        'The Q3 List',
      });
      final polsia = workspace.worldNodes.singleWhere(
        (node) => node.title == 'Polsia',
      );
      expect(polsia.summary, contains('A 200-person AI company'));
      expect(
        workspace.characters.where(
          (character) =>
              character.name == 'Description' ||
              character.name == 'Relationships',
        ),
        isEmpty,
      );
    case 'hamlet':
      expect(sceneTitles.first, 'Elsinore. A platform before the Castle');
      expect(await bodyAt(0), contains('Barnardo'));
      expect(
        workspace.characters.map((character) => character.name).toSet(),
        containsAll(['Hamlet', 'Ophelia', 'King']),
      );
      expect(workspace.worldNodes, isEmpty);
    case 'ai-novel-lab':
      expect(sceneTitles.first, '第1章 死亡回档');
      expect(sceneTitles[1], '第2章 面试？我是来教你们写代码的');
      expect(sceneTitles[3], '第4章 这也配叫代码？');
      expect(sceneTitles.last, '第100章 永恒的代码');
      expect(await bodyAt(0), contains('最后一行代码敲下回车的瞬间'));
      final secondBody = await bodyAt(1);
      expect(secondBody, contains('会议室的门被推开'));
      expect(secondBody, isNot(contains('## 第2章')));
      expect(projectSummary, contains('林峰'));
      expect(projectSummary, contains('核心设定'));
  }
}

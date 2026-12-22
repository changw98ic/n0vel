import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_workspace_storage.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/features/import_export/data/external_document_importer.dart';
import 'package:novel_writer/features/import_export/data/local_file_picker.dart';
import 'package:novel_writer/features/import_export/data/markdown_zip_exporter.dart';
import 'package:novel_writer/features/import_export/data/standard_format_exporter.dart';
import 'package:novel_writer/features/workbench/data/quick_mark_storage.dart';
import 'package:novel_writer/features/workbench/data/quick_mark_store.dart';
import 'package:novel_writer/features/workbench/data/sub_scene_store.dart';
import 'package:novel_writer/features/workbench/domain/quick_mark_models.dart';

import 'test_support/test_registry.dart';

void main() {
  test(
    'export and import preserve manually edited volume and chapter labels',
    () async {
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_export_fix_vol_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final sourceRegistry = createTestRegistry();
      addTearDown(sourceRegistry.disposeAll);
      final workspace = sourceRegistry.resolve<AppWorkspaceStore>();
      final draft = sourceRegistry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '分卷往返');
      workspace.createScene(
        '启程',
        chapterLabel: '第 1 章',
        volumeTitle: '第一卷 海港',
        summary: '海港启程摘要',
      );
      await draft.updateTextAndPersist('启程正文。');
      workspace.createScene(
        '第二章 旧事',
        chapterLabel: '第 2 章',
        volumeTitle: '第一卷 海港',
        summary: '旧事摘要',
      );
      await draft.updateTextAndPersist('旧事正文。');
      workspace.createScene(
        '家书',
        chapterLabel: '第三章',
        volumeTitle: '第二卷 故乡',
        summary: '故乡家书摘要',
      );
      await draft.updateTextAndPersist('家书正文。');
      workspace.createScene(
        '尾声',
        chapterLabel: '第 1 章',
        volumeTitle: '第二卷 故乡',
        summary: '尾声摘要',
      );
      await draft.updateTextAndPersist('尾声正文。');
      workspace.createScene('间章', chapterLabel: '第 5 章', summary: '间章摘要');
      await draft.updateTextAndPersist('间章正文。');

      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      expect(_centralDirectoryPaths(File(exported.zipPath)), [
        '分卷往返/大纲.md',
        '分卷往返/正文/第一卷 海港/第01章_启程.md',
        '分卷往返/正文/第一卷 海港/第二章 旧事.md',
        '分卷往返/正文/第二卷 故乡/第三章_家书.md',
        '分卷往返/正文/第二卷 故乡/第01章_尾声.md',
        '分卷往返/正文/第05章_间章.md',
        '分卷往返/作品结构.json',
      ]);

      final collected = collectImportFilesSync([exported.zipPath]);
      addTearDown(collected.cleanup);
      final outline = _extractedFileContent(collected, '大纲.md');
      expect(outline, contains('### 第一卷 海港'));
      expect(outline, contains('### 第二卷 故乡'));
      expect(outline, contains('- 第01章 启程：海港启程摘要'));
      expect(outline, contains('- 第二章 旧事：旧事摘要'));
      expect(outline, contains('- 第三章 家书：故乡家书摘要'));
      expect(outline, contains('- 第01章 尾声：尾声摘要'));
      expect(outline, contains('- 第05章 间章：间章摘要'));
      expect(
        outline.indexOf('- 第05章 间章：间章摘要'),
        lessThan(outline.indexOf('### 第一卷 海港')),
      );
      expect(
        outline.indexOf('### 第一卷 海港'),
        lessThan(outline.indexOf('- 第01章 启程：海港启程摘要')),
      );
      expect(
        outline.indexOf('- 第二章 旧事：旧事摘要'),
        lessThan(outline.indexOf('### 第二卷 故乡')),
      );
      expect(
        outline.indexOf('### 第二卷 故乡'),
        lessThan(outline.indexOf('- 第三章 家书：故乡家书摘要')),
      );
      expect(
        outline.indexOf('- 第三章 家书：故乡家书摘要'),
        lessThan(outline.indexOf('- 第01章 尾声：尾声摘要')),
      );
      expect(outline, isNot(contains('第一卷 海港 第01章')));
      expect(outline, isNot(contains('第二卷 故乡 第三章')));

      final manifest =
          jsonDecode(_extractedFileContent(collected, '作品结构.json'))
              as Map<String, Object?>;
      final manuscriptEntries = [
        for (final raw in manifest['files']! as List<Object?>)
          if (raw is Map && raw['role'] == 'manuscript') raw,
      ];
      expect(manuscriptEntries.map((entry) => entry['path']).toList(), [
        '正文/第一卷 海港/第01章_启程.md',
        '正文/第一卷 海港/第二章 旧事.md',
        '正文/第二卷 故乡/第三章_家书.md',
        '正文/第二卷 故乡/第01章_尾声.md',
        '正文/第05章_间章.md',
      ]);
      expect(manuscriptEntries.map((entry) => entry['chapterLabel']).toList(), [
        '第 1 章',
        '第 2 章',
        '第三章',
        '第 1 章',
        '第 5 章',
      ]);
      expect(manuscriptEntries.map((entry) => entry['title']).toList(), [
        '启程',
        '第二章 旧事',
        '家书',
        '尾声',
        '间章',
      ]);
      expect(manuscriptEntries.map((entry) => entry['volume']).toList(), [
        '第一卷 海港',
        '第一卷 海港',
        '第二卷 故乡',
        '第二卷 故乡',
        '',
      ]);

      final plan = await prepareExternalImportFromPaths([exported.zipPath]);
      final plannedChapters = [
        for (final item in plan.items)
          if (item.role == ImportedDocumentRole.manuscript) ...item.chapters,
      ];
      expect(plannedChapters.map((chapter) => chapter.title).toList(), [
        '启程',
        '第二章 旧事',
        '家书',
        '尾声',
        '间章',
      ]);
      expect(plannedChapters.map((chapter) => chapter.chapterLabel).toList(), [
        '第 1 章',
        '第 2 章',
        '第三章',
        '第 1 章',
        '第 5 章',
      ]);

      final targetRegistry = createTestRegistry();
      addTearDown(targetRegistry.disposeAll);
      final targetWorkspace = targetRegistry.resolve<AppWorkspaceStore>();
      final targetDraft = targetRegistry.resolve<AppDraftStore>();
      final imported = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: targetWorkspace,
        draftStore: targetDraft,
      );
      expect(imported.chapterCount, 5);
      expect(targetWorkspace.scenes.map((scene) => scene.title).toList(), [
        '启程',
        '第二章 旧事',
        '家书',
        '尾声',
        '间章',
      ]);
      expect(
        targetWorkspace.scenes.map((scene) => scene.chapterLabel).toList(),
        ['第 1 章', '第 2 章', '第三章', '第 1 章', '第 5 章'],
      );
      expect(
        targetWorkspace.scenes.map((scene) => scene.volumeTitle).toList(),
        ['第一卷 海港', '第一卷 海港', '第二卷 故乡', '第二卷 故乡', ''],
      );
      expect(targetWorkspace.scenes.map((scene) => scene.summary).toList(), [
        '海港启程摘要',
        '旧事摘要',
        '故乡家书摘要',
        '尾声摘要',
        '间章摘要',
      ]);
      final bodies = [
        for (final scene in targetWorkspace.scenes)
          await targetDraft.readTextForScope(
            '${imported.project.id}::${scene.id}',
          ),
      ];
      expect(bodies, ['启程正文。', '旧事正文。', '家书正文。', '尾声正文。', '间章正文。']);
    },
  );

  test(
    'structure manifest without canonical chapter fields reports unresolved structure',
    () async {
      final root = Directory.systemTemp.createTempSync(
        'n0vel_export_fix_manifest_strict_',
      );
      addTearDown(() => root.deleteSync(recursive: true));
      final bookDir = Directory('${root.path}/不完整备份')
        ..createSync(recursive: true);
      Directory('${bookDir.path}/正文').createSync(recursive: true);
      File(
        '${bookDir.path}/正文/第01章_开篇.md',
      ).writeAsStringSync('# 第01章 开篇\n\n开篇正文。');
      File('${bookDir.path}/作品结构.json').writeAsStringSync(
        jsonEncode({
          'schemaVersion': 1,
          'files': [
            {
              'path': '正文/第01章_开篇.md',
              'role': 'manuscript',
              'entryLevel': 1,
              'order': 1,
            },
          ],
        }),
      );

      final plan = await prepareExternalImportFromPaths([bookDir.path]);
      expect(plan.unreadableFiles, isEmpty);
      expect(plan.unresolvedStructureCount, 2);
      final chapters = [
        for (final item in plan.items)
          if (item.role == ImportedDocumentRole.manuscript) ...item.chapters,
      ];
      expect(chapters.map((chapter) => chapter.title), ['第01章 开篇']);
    },
  );

  test(
    'same chapter title in different volumes keeps paths and outline summaries separate',
    () async {
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_export_fix_volumes_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final sourceRegistry = createTestRegistry();
      addTearDown(sourceRegistry.disposeAll);
      final workspace = sourceRegistry.resolve<AppWorkspaceStore>();
      final draft = sourceRegistry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '双卷同名');
      workspace.createScene(
        '重逢',
        chapterLabel: '第 1 章',
        volumeTitle: '第一卷',
        summary: '第一卷重逢摘要',
      );
      await draft.updateTextAndPersist('第一卷正文。');
      workspace.createScene(
        '重逢',
        chapterLabel: '第 1 章',
        volumeTitle: '第二卷',
        summary: '第二卷重逢摘要',
      );
      await draft.updateTextAndPersist('第二卷正文。');

      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      expect(_centralDirectoryPaths(File(exported.zipPath)), [
        '双卷同名/大纲.md',
        '双卷同名/正文/第一卷/第01章_重逢.md',
        '双卷同名/正文/第二卷/第01章_重逢.md',
        '双卷同名/作品结构.json',
      ]);
      final collected = collectImportFilesSync([exported.zipPath]);
      addTearDown(collected.cleanup);
      final outline = _extractedFileContent(collected, '大纲.md');
      expect(outline, contains('### 第一卷'));
      expect(outline, contains('### 第二卷'));
      expect(outline, contains('- 第01章 重逢：第一卷重逢摘要'));
      expect(outline, contains('- 第01章 重逢：第二卷重逢摘要'));

      final plan = await prepareExternalImportFromPaths([exported.zipPath]);
      final targetRegistry = createTestRegistry();
      addTearDown(targetRegistry.disposeAll);
      final targetWorkspace = targetRegistry.resolve<AppWorkspaceStore>();
      final targetDraft = targetRegistry.resolve<AppDraftStore>();
      final imported = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: targetWorkspace,
        draftStore: targetDraft,
      );
      expect(imported.chapterCount, 2);
      expect(targetWorkspace.scenes.map((scene) => scene.title).toList(), [
        '重逢',
        '重逢',
      ]);
      expect(
        targetWorkspace.scenes.map((scene) => scene.chapterLabel).toList(),
        ['第 1 章', '第 1 章'],
      );
      expect(
        targetWorkspace.scenes.map((scene) => scene.volumeTitle).toList(),
        ['第一卷', '第二卷'],
      );
      expect(targetWorkspace.scenes.map((scene) => scene.summary).toList(), [
        '第一卷重逢摘要',
        '第二卷重逢摘要',
      ]);
    },
  );

  test(
    'same-volume chapter filename collisions receive stable suffixes',
    () async {
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_export_fix_collision_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final sourceRegistry = createTestRegistry();
      addTearDown(sourceRegistry.disposeAll);
      final workspace = sourceRegistry.resolve<AppWorkspaceStore>();
      final draft = sourceRegistry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '重名章节');
      workspace.createScene('同名', chapterLabel: '第 1 章', volumeTitle: '第一卷');
      await draft.updateTextAndPersist('第一份。');
      workspace.createScene('同名', chapterLabel: '第 1 章', volumeTitle: '第一卷');
      await draft.updateTextAndPersist('第二份。');

      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      final paths = _centralDirectoryPaths(File(exported.zipPath));
      expect(paths.where((path) => path.startsWith('重名章节/正文/')).toList(), [
        '重名章节/正文/第一卷/第01章_同名.md',
        '重名章节/正文/第一卷/第01章_同名_2.md',
      ]);

      final plan = await prepareExternalImportFromPaths([exported.zipPath]);
      final targetRegistry = createTestRegistry();
      addTearDown(targetRegistry.disposeAll);
      final targetWorkspace = targetRegistry.resolve<AppWorkspaceStore>();
      final targetDraft = targetRegistry.resolve<AppDraftStore>();
      final imported = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: targetWorkspace,
        draftStore: targetDraft,
      );
      expect(imported.chapterCount, 2);
      expect(targetWorkspace.scenes.map((scene) => scene.title).toList(), [
        '同名',
        '同名',
      ]);
      expect(
        targetWorkspace.scenes.map((scene) => scene.chapterLabel).toList(),
        ['第 1 章', '第 1 章'],
      );
      expect(
        targetWorkspace.scenes.map((scene) => scene.volumeTitle).toList(),
        ['第一卷', '第一卷'],
      );
      final bodies = [
        for (final scene in targetWorkspace.scenes)
          await targetDraft.readTextForScope(
            '${imported.project.id}::${scene.id}',
          ),
      ];
      expect(bodies, ['第一份。', '第二份。']);
    },
  );

  test(
    'single-file exports include volume and chapter label headings',
    () async {
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_export_fix_single_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '单文件');
      workspace.createScene(
        '仓库雨夜',
        chapterLabel: '第 1 章',
        volumeTitle: '第一卷 海港',
      );
      await draft.updateTextAndPersist('雨声不断。');

      final markdownFile = await exportProjectAsSingleFile(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
        format: StandardExportFormat.markdown,
        mode: StandardExportMode.fullProject,
      );
      final markdown = markdownFile.readAsStringSync();
      expect(markdown, contains('### 第一卷 海港 · 第 1 章 · 仓库雨夜'));
      expect(markdown, contains('第一卷 海港 · 第 1 章 · 仓库雨夜\n\n雨声不断。'));

      final htmlFile = await exportProjectAsSingleFile(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
        format: StandardExportFormat.html,
        mode: StandardExportMode.fullProject,
      );
      final html = htmlFile.readAsStringSync();
      expect(html, contains('<li>第一卷 海港 · 第 1 章 · 仓库雨夜</li>'));
    },
  );

  test('pinned outline and unlinked state survive export and import', () async {
    final exportDir = Directory.systemTemp.createTempSync(
      'n0vel_export_fix_links_',
    );
    addTearDown(() => exportDir.deleteSync(recursive: true));
    final sourceRegistry = createTestRegistry();
    addTearDown(sourceRegistry.disposeAll);
    final workspace = sourceRegistry.resolve<AppWorkspaceStore>();
    final draft = sourceRegistry.resolve<AppDraftStore>();
    workspace.createProject(projectName: '关联往返');
    final outlineA = workspace.createWorldNode(
      title: '第1章 开端',
      type: '细纲',
      summary: '细纲A',
    )!;
    final outlineB = workspace.createWorldNode(
      title: '第2章 转折',
      type: '细纲',
      summary: '细纲B',
    )!;
    final setting = workspace.createWorldNode(
      title: '旧港',
      type: '设定',
      summary: '港口设定',
    )!;
    workspace.createScene(
      '第1章 开端',
      chapterLabel: '第 1 章',
      volumeTitle: '第一卷 起程',
    );
    final sceneA = workspace.currentScene;
    expect(workspace.pinnedOutlineNodeIdForScene(sceneA.id), outlineA.id);
    expect(
      workspace.worldNodes
          .singleWhere((node) => node.id == outlineA.id)
          .linkedSceneIds,
      contains(sceneA.id),
    );
    workspace.setWorldNodeSceneLinked(
      nodeId: outlineA.id,
      sceneId: sceneA.id,
      linked: false,
    );
    workspace.setPinnedOutlineNodeId(sceneId: sceneA.id, nodeId: null);
    await draft.updateTextAndPersist('开端正文。');

    workspace.createScene(
      '第2章 转折',
      chapterLabel: '第 2 章',
      volumeTitle: '第一卷 起程',
    );
    final sceneB = workspace.currentScene;
    expect(workspace.pinnedOutlineNodeIdForScene(sceneB.id), outlineB.id);
    workspace.setWorldNodeSceneLinked(
      nodeId: setting.id,
      sceneId: sceneB.id,
      linked: true,
    );
    await draft.updateTextAndPersist('转折正文。');
    expect(
      workspace.worldNodes
          .singleWhere((node) => node.id == outlineB.id)
          .linkedSceneIds,
      contains(sceneB.id),
    );
    expect(
      workspace.worldNodes
          .singleWhere((node) => node.id == setting.id)
          .linkedSceneIds,
      contains(sceneB.id),
    );

    final exported = await exportProjectAsMarkdownZip(
      workspaceStore: workspace,
      draftStore: draft,
      outputDirectory: exportDir,
    );
    final collected = collectImportFilesSync([exported.zipPath]);
    addTearDown(collected.cleanup);
    final manifest =
        jsonDecode(_extractedFileContent(collected, '作品结构.json'))
            as Map<String, Object?>;
    final states = (manifest['sceneStates']! as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(states, hasLength(2));
    expect(states[0]['sceneTitle'], '第1章 开端');
    expect(states[0]['pinnedOutlineNode'], isNull);
    expect(states[0]['linkedWorldNodes'], isEmpty);
    final pinned = states[1]['pinnedOutlineNode']! as Map<String, Object?>;
    expect(pinned['title'], '第2章 转折');
    expect(pinned['type'], '细纲');
    final linked = (states[1]['linkedWorldNodes']! as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(linked.map((entry) => entry['title']).toSet(), {'第2章 转折', '旧港'});

    final plan = await prepareExternalImportFromPaths([exported.zipPath]);
    expect(plan.sceneOutlineStates, hasLength(2));
    expect(plan.sceneOutlineStates[0].pinnedOutlineNode, isNull);
    expect(plan.sceneOutlineStates[0].linkedWorldNodes, isEmpty);
    expect(plan.sceneOutlineStates[1].pinnedOutlineNode?.title, '第2章 转折');

    final targetRegistry = createTestRegistry();
    addTearDown(targetRegistry.disposeAll);
    final targetWorkspace = targetRegistry.resolve<AppWorkspaceStore>();
    final targetDraft = targetRegistry.resolve<AppDraftStore>();
    final imported = await applyExternalImportPlan(
      plan: plan,
      workspaceStore: targetWorkspace,
      draftStore: targetDraft,
    );
    expect(imported.chapterCount, 2);
    expect(targetWorkspace.scenes.map((scene) => scene.title).toList(), [
      '第1章 开端',
      '第2章 转折',
    ]);
    final targetA = targetWorkspace.scenes[0];
    final targetB = targetWorkspace.scenes[1];
    final targetOutlineA = targetWorkspace.worldNodes.singleWhere(
      (node) => node.title == '第1章 开端',
    );
    final targetOutlineB = targetWorkspace.worldNodes.singleWhere(
      (node) => node.title == '第2章 转折',
    );
    final targetSetting = targetWorkspace.worldNodes.singleWhere(
      (node) => node.title == '旧港',
    );
    expect(targetWorkspace.pinnedOutlineNodeIdForScene(targetA.id), isNull);
    expect(targetOutlineA.linkedSceneIds, isEmpty);
    expect(targetOutlineB.linkedSceneIds, contains(targetB.id));
    expect(targetSetting.linkedSceneIds, contains(targetB.id));
    expect(targetOutlineA.linkedSceneIds, isNot(contains(targetA.id)));
    expect(targetOutlineA.linkedSceneIds, isNot(contains(targetB.id)));
    expect(targetOutlineB.linkedSceneIds, isNot(contains(targetA.id)));
    expect(targetSetting.linkedSceneIds, isNot(contains(targetA.id)));
    expect(
      targetWorkspace.pinnedOutlineNodeIdForScene(targetB.id),
      targetOutlineB.id,
    );
  });

  test(
    'annotation import reports imported, author skipped, and unmatched counts separately',
    () async {
      const body = '开场。\n甲说：“知道了。”\n收束。';
      const quote = '知道了。';
      final start = body.indexOf(quote);
      final plan = ExternalImportPlan(
        bookTitle: '批注统计',
        items: [
          const ImportedDocumentItem(
            sourceName: '第一章 统计.md',
            content: '# 第一章 统计\n\n$body',
            role: ImportedDocumentRole.manuscript,
            exportedChapter: ParsedChapter(
              title: '第一章 统计',
              body: body,
              chapterLabel: '第 1 章',
              sourcePath: '第一章 统计.md',
            ),
          ),
        ],
        annotationScenes: [
          ImportedSceneAnnotations(
            sceneTitle: '第一章 统计',
            chapterLabel: '第 1 章',
            manuscriptPath: '第一章 统计.md',
            annotations: [
              ImportedAnnotationRecord(
                category: 'custom',
                note: '成功批注',
                status: 'open',
                quotedText: quote,
                startOffset: start,
                endOffset: start + quote.length,
                offsetReliable: true,
                createdAtMs: 1,
                updatedAtMs: 1,
              ),
              const ImportedAnnotationRecord(
                category: 'custom',
                note: '找不到原句',
                status: 'open',
                quotedText: '不存在的句子',
                startOffset: 0,
                endOffset: 5,
                offsetReliable: true,
                createdAtMs: 1,
                updatedAtMs: 1,
              ),
            ],
          ),
          ImportedSceneAnnotations(
            sceneTitle: '不存在章节',
            chapterLabel: '第 9 章',
            manuscriptPath: '不存在章节.md',
            annotations: [
              ImportedAnnotationRecord(
                category: 'custom',
                note: '缺少章节',
                status: 'open',
                quotedText: quote,
                startOffset: start,
                endOffset: start + quote.length,
                offsetReliable: true,
                createdAtMs: 1,
                updatedAtMs: 1,
              ),
            ],
          ),
        ],
        invalidAnnotationCount: 1,
      );

      final applied = await _applyToFreshRegistry(plan);
      expect(applied.result.annotationCount, 1);
      expect(applied.result.authorSkippedAnnotationCount, 0);
      expect(applied.result.unmatchedAnnotationCount, 2);
      expect(applied.result.invalidAnnotationCount, 1);
      expect(applied.result.skippedAnnotationCount, 3);
      expect(
        applied.result.skippedAnnotationCount,
        applied.result.authorSkippedAnnotationCount +
            applied.result.unmatchedAnnotationCount +
            applied.result.invalidAnnotationCount,
      );
      final scene = applied.workspace.scenes.single;
      final annotations = applied.marks.annotationsForScene(
        '${applied.result.project.id}::${scene.id}',
      );
      expect(annotations.map((annotation) => annotation.note).toList(), [
        '成功批注',
      ]);
    },
  );

  test(
    'explicit annotation skip counts as author skipped while unselected ambiguity is unmatched',
    () async {
      const body = '甲说：“知道了。”\n乙说：“知道了。”';
      const quote = '知道了。';
      final secondStart = body.lastIndexOf(quote);
      const plan = ExternalImportPlan(
        bookTitle: '歧义统计',
        items: [
          ImportedDocumentItem(
            sourceName: '第一章 双句.md',
            content: '# 第一章 双句\n\n$body',
            role: ImportedDocumentRole.manuscript,
            exportedChapter: ParsedChapter(
              title: '第一章 双句',
              body: body,
              chapterLabel: '第 1 章',
              sourcePath: '第一章 双句.md',
            ),
          ),
        ],
        annotationScenes: [
          ImportedSceneAnnotations(
            sceneTitle: '第一章 双句',
            chapterLabel: '第 1 章',
            manuscriptPath: '第一章 双句.md',
            annotations: [
              ImportedAnnotationRecord(
                category: 'custom',
                note: '歧义批注',
                status: 'open',
                quotedText: quote,
                startOffset: 0,
                endOffset: quote.length,
                offsetReliable: true,
                createdAtMs: 1,
                updatedAtMs: 1,
              ),
            ],
          ),
        ],
      );
      expect(findAmbiguousAnnotationPlacements(plan), hasLength(1));

      final noChoice = await _applyToFreshRegistry(plan);
      expect(noChoice.result.annotationCount, 0);
      expect(noChoice.result.authorSkippedAnnotationCount, 0);
      expect(noChoice.result.unmatchedAnnotationCount, 1);
      expect(noChoice.result.skippedAnnotationCount, 1);

      final skipped = await _applyToFreshRegistry(
        plan.copyWith(
          annotationPlacementSelections: {
            importedAnnotationPlacementKey(0, 0): null,
          },
        ),
      );
      expect(skipped.result.annotationCount, 0);
      expect(skipped.result.authorSkippedAnnotationCount, 1);
      expect(skipped.result.unmatchedAnnotationCount, 0);
      expect(skipped.result.skippedAnnotationCount, 1);

      final chosen = await _applyToFreshRegistry(
        plan.copyWith(
          annotationPlacementSelections: {
            importedAnnotationPlacementKey(0, 0): secondStart,
          },
        ),
      );
      expect(chosen.result.annotationCount, 1);
      expect(chosen.result.authorSkippedAnnotationCount, 0);
      expect(chosen.result.unmatchedAnnotationCount, 0);
      expect(chosen.result.skippedAnnotationCount, 0);
      final chosenScene = chosen.workspace.scenes.single;
      final chosenAnnotation = chosen.marks
          .annotationsForScene('${chosen.result.project.id}::${chosenScene.id}')
          .single;
      expect(chosenAnnotation.anchor.effectiveStart, secondStart);
    },
  );

  test(
    'bad annotation records are skipped without discarding valid records from the same file',
    () async {
      final root = Directory.systemTemp.createTempSync(
        'n0vel_export_fix_badanno_',
      );
      addTearDown(() => root.deleteSync(recursive: true));
      final bookDir = Directory('${root.path}/旧批注')
        ..createSync(recursive: true);
      Directory('${bookDir.path}/正文').createSync(recursive: true);
      File(
        '${bookDir.path}/大纲.md',
      ).writeAsStringSync('# 旧批注\n\n## 章节目录\n\n- 第01章 批注：批注摘要\n');
      const body = '甲说：“知道了。”\n乙说：“明白了。”';
      const quote = '明白了。';
      final start = body.indexOf(quote);
      File(
        '${bookDir.path}/正文/第01章_批注.md',
      ).writeAsStringSync('# 第01章 批注\n\n$body');
      File('${bookDir.path}/作品结构.json').writeAsStringSync(
        jsonEncode({
          'schemaVersion': 1,
          'files': [
            {
              'path': '正文/第01章_批注.md',
              'role': 'manuscript',
              'entryLevel': 1,
              'order': 1,
              'volume': '',
              'chapterLabel': '第 1 章',
              'title': '第01章 批注',
            },
          ],
          'sceneStates': [],
        }),
      );
      File('${bookDir.path}/批注.json').writeAsStringSync(
        jsonEncode({
          'schemaVersion': 1,
          'scenes': [
            {
              'sceneTitle': '第01章 批注',
              'chapterLabel': '第 1 章',
              'volumeTitle': '',
              'manuscriptPath': '正文/第01章_批注.md',
              'annotations': [
                {
                  'category': 'custom',
                  'note': '有效批注',
                  'status': 'open',
                  'quotedText': quote,
                  'startOffset': start,
                  'endOffset': start + quote.length,
                  'offsetReliable': true,
                  'createdAtMs': 1,
                  'updatedAtMs': 1,
                },
                {
                  'category': 'custom',
                  'note': '坏记录',
                  'status': 'open',
                  'quotedText': quote,
                  'startOffset': 'bad',
                  'endOffset': 0,
                  'createdAtMs': 1,
                  'updatedAtMs': 1,
                },
                {
                  'category': 'custom',
                  'note': '找不到原句',
                  'status': 'open',
                  'quotedText': '不存在的句子',
                  'startOffset': 0,
                  'endOffset': 5,
                  'offsetReliable': true,
                  'createdAtMs': 1,
                  'updatedAtMs': 1,
                },
              ],
            },
          ],
        }),
      );

      final plan = await prepareExternalImportFromPaths([bookDir.path]);
      expect(plan.annotationScenes, hasLength(1));
      expect(plan.annotationScenes.single.annotations, hasLength(2));
      expect(plan.invalidAnnotationCount, 1);

      final applied = await _applyToFreshRegistry(plan);
      expect(applied.result.annotationCount, 1);
      expect(applied.result.authorSkippedAnnotationCount, 0);
      expect(applied.result.unmatchedAnnotationCount, 1);
      expect(applied.result.invalidAnnotationCount, 1);
      expect(applied.result.skippedAnnotationCount, 2);
      final scene = applied.workspace.scenes.single;
      final annotations = applied.marks.annotationsForScene(
        '${applied.result.project.id}::${scene.id}',
      );
      expect(annotations.map((annotation) => annotation.note).toList(), [
        '有效批注',
      ]);
    },
  );

  test('annotation write failures propagate out of import', () async {
    const body = '甲说：“明白了。”';
    const quote = '明白了。';
    final start = body.indexOf(quote);
    final plan = ExternalImportPlan(
      bookTitle: '写入失败',
      items: [
        const ImportedDocumentItem(
          sourceName: '第一章 写入.md',
          content: '# 第一章 写入\n\n$body',
          role: ImportedDocumentRole.manuscript,
          exportedChapter: ParsedChapter(
            title: '第一章 写入',
            body: body,
            chapterLabel: '第 1 章',
            sourcePath: '第一章 写入.md',
          ),
        ),
      ],
      annotationScenes: [
        ImportedSceneAnnotations(
          sceneTitle: '第一章 写入',
          chapterLabel: '第 1 章',
          manuscriptPath: '第一章 写入.md',
          annotations: [
            ImportedAnnotationRecord(
              category: 'custom',
              note: '写入失败',
              status: 'open',
              quotedText: quote,
              startOffset: start,
              endOffset: start + quote.length,
              offsetReliable: true,
              createdAtMs: 1,
              updatedAtMs: 1,
            ),
          ],
        ),
      ],
    );
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    final draft = registry.resolve<AppDraftStore>();
    final failingMarks = QuickMarkStore(
      storage: _ThrowingQuickMarkStorage(),
      workspaceStore: workspace,
    );
    addTearDown(failingMarks.dispose);

    await expectLater(
      applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
        quickMarkStore: failingMarks,
      ),
      throwsA(isA<StateError>()),
    );
  });

  test(
    'custom chapter labels restore exact title, label, volume, order and body',
    () async {
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_export_fix_custom_label_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final sourceRegistry = createTestRegistry();
      addTearDown(sourceRegistry.disposeAll);
      final workspace = sourceRegistry.resolve<AppWorkspaceStore>();
      final draft = sourceRegistry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '自定义标签');
      const prologueBody =
          '楔子正文第一段。\n\n## 小节\n\n楔子正文第二段。\n\n# 番外\n\n正文中的标题不应拆分。';
      const extraBody = '番外正文。\n\n## 备注\n\n更多番外。';
      const finaleBody = '终幕正文。';
      workspace.createScene('开端', chapterLabel: '楔子', summary: '楔子摘要');
      await draft.updateTextAndPersist(prologueBody);
      workspace.createScene(
        '远行',
        chapterLabel: '番外',
        volumeTitle: '外传卷',
        summary: '番外摘要',
      );
      await draft.updateTextAndPersist(extraBody);
      workspace.createScene(
        '落幕',
        chapterLabel: '终幕',
        volumeTitle: '外传卷',
        summary: '终幕摘要',
      );
      await draft.updateTextAndPersist(finaleBody);

      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      final paths = _centralDirectoryPaths(File(exported.zipPath));
      expect(paths, [
        '自定义标签/大纲.md',
        '自定义标签/正文/楔子_开端.md',
        '自定义标签/正文/外传卷/番外_远行.md',
        '自定义标签/正文/外传卷/终幕_落幕.md',
        '自定义标签/作品结构.json',
      ]);
      final collected = collectImportFilesSync([exported.zipPath]);
      addTearDown(collected.cleanup);
      final manifest =
          jsonDecode(_extractedFileContent(collected, '作品结构.json'))
              as Map<String, Object?>;
      final manuscriptEntries = [
        for (final raw in manifest['files']! as List<Object?>)
          if (raw is Map && raw['role'] == 'manuscript') raw,
      ];
      expect(manuscriptEntries.map((entry) => entry['path']).toList(), [
        '正文/楔子_开端.md',
        '正文/外传卷/番外_远行.md',
        '正文/外传卷/终幕_落幕.md',
      ]);
      expect(manuscriptEntries.map((entry) => entry['chapterLabel']).toList(), [
        '楔子',
        '番外',
        '终幕',
      ]);
      expect(manuscriptEntries.map((entry) => entry['title']).toList(), [
        '开端',
        '远行',
        '落幕',
      ]);
      expect(manuscriptEntries.map((entry) => entry['order']).toList(), [
        1,
        2,
        3,
      ]);

      final plan = await prepareExternalImportFromPaths([exported.zipPath]);
      final planned = [
        for (final item in plan.items)
          if (item.role == ImportedDocumentRole.manuscript) ...item.chapters,
      ];
      expect(planned.map((chapter) => chapter.title).toList(), [
        '开端',
        '远行',
        '落幕',
      ]);
      expect(planned.map((chapter) => chapter.chapterLabel).toList(), [
        '楔子',
        '番外',
        '终幕',
      ]);
      expect(planned.map((chapter) => chapter.volumeTitle).toList(), [
        '',
        '外传卷',
        '外传卷',
      ]);
      expect(planned.map((chapter) => chapter.body).toList(), [
        prologueBody,
        extraBody,
        finaleBody,
      ]);
      expect(planned.map((chapter) => chapter.sourcePath).toList(), [
        '正文/楔子_开端.md',
        '正文/外传卷/番外_远行.md',
        '正文/外传卷/终幕_落幕.md',
      ]);

      final targetRegistry = createTestRegistry();
      addTearDown(targetRegistry.disposeAll);
      final targetWorkspace = targetRegistry.resolve<AppWorkspaceStore>();
      final targetDraft = targetRegistry.resolve<AppDraftStore>();
      final imported = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: targetWorkspace,
        draftStore: targetDraft,
      );
      expect(imported.chapterCount, 3);
      expect(targetWorkspace.scenes.map((scene) => scene.title).toList(), [
        '开端',
        '远行',
        '落幕',
      ]);
      expect(
        targetWorkspace.scenes.map((scene) => scene.chapterLabel).toList(),
        ['楔子', '番外', '终幕'],
      );
      expect(
        targetWorkspace.scenes.map((scene) => scene.volumeTitle).toList(),
        ['', '外传卷', '外传卷'],
      );
      expect(targetWorkspace.scenes.map((scene) => scene.summary).toList(), [
        '楔子摘要',
        '番外摘要',
        '终幕摘要',
      ]);
      final bodies = [
        for (final scene in targetWorkspace.scenes)
          await targetDraft.readTextForScope(
            '${imported.project.id}::${scene.id}',
          ),
      ];
      expect(bodies, [prologueBody, extraBody, finaleBody]);
    },
  );

  test(
    'only the first imported chapter reuses the placeholder scene',
    () async {
      const plan = ExternalImportPlan(
        bookTitle: '占位章覆盖',
        items: [
          ImportedDocumentItem(
            sourceName: '第01章 等待命名.md',
            content: '# 第01章 等待命名\n\n第一章正文。',
            role: ImportedDocumentRole.manuscript,
            exportedChapter: ParsedChapter(
              title: '等待命名',
              body: '第一章正文。',
              chapterLabel: '第 1 章',
            ),
          ),
          ImportedDocumentItem(
            sourceName: '第02章 第二章.md',
            content: '# 第02章 第二章\n\n第二章正文。',
            role: ImportedDocumentRole.manuscript,
            exportedChapter: ParsedChapter(
              title: '第二章',
              body: '第二章正文。',
              chapterLabel: '第 2 章',
            ),
          ),
        ],
      );
      final applied = await _applyToFreshRegistry(plan);
      expect(applied.result.chapterCount, 2);
      expect(applied.workspace.scenes, hasLength(2));
      final first = applied.workspace.scenes[0];
      final second = applied.workspace.scenes[1];
      expect(first.id, isNot(second.id));
      expect(first.title, '等待命名');
      expect(second.title, '第二章');
      final bodies = [
        await applied.draft.readTextForScope(
          '${applied.result.project.id}::${first.id}',
        ),
        await applied.draft.readTextForScope(
          '${applied.result.project.id}::${second.id}',
        ),
      ];
      expect(bodies, ['第一章正文。', '第二章正文。']);
    },
  );

  test(
    'overlapping quote matches stay ambiguous until the author chooses a position',
    () async {
      const text = '哈哈哈';
      const quote = '哈哈';
      final inspection = inspectImportedTextRange(
        text,
        quotedText: quote,
        startOffset: 0,
        endOffset: 2,
        trustOffsets: false,
      );
      expect(inspection.exactStart, isNull);
      expect(
        inspection.candidates
            .map((candidate) => candidate.startOffset)
            .toList(),
        [0, 1],
      );
      expect(
        inspection.candidates.map((candidate) => candidate.endOffset).toList(),
        [2, 3],
      );
      expect(inspection.candidates[0].snippet, contains('【哈哈】哈'));
      expect(inspection.candidates[1].snippet, contains('哈【哈哈】'));
      expect(
        inspectImportedTextRange(
          text,
          quotedText: '',
          startOffset: 0,
          endOffset: 0,
        ).candidates,
        isEmpty,
      );

      const plan = ExternalImportPlan(
        bookTitle: '重叠引用',
        items: [
          ImportedDocumentItem(
            sourceName: '第01章 重叠.md',
            content: '# 第01章 重叠\n\n$text',
            role: ImportedDocumentRole.manuscript,
            exportedChapter: ParsedChapter(
              title: '第01章 重叠',
              body: text,
              chapterLabel: '第 1 章',
              sourcePath: '第01章 重叠.md',
            ),
          ),
        ],
        annotationScenes: [
          ImportedSceneAnnotations(
            sceneTitle: '第01章 重叠',
            chapterLabel: '第 1 章',
            manuscriptPath: '第01章 重叠.md',
            annotations: [
              ImportedAnnotationRecord(
                category: 'custom',
                note: '重叠批注',
                status: 'open',
                quotedText: quote,
                startOffset: 0,
                endOffset: 2,
                offsetReliable: false,
                createdAtMs: 1,
                updatedAtMs: 1,
              ),
            ],
          ),
        ],
      );
      final prompts = findAmbiguousAnnotationPlacements(plan);
      expect(prompts, hasLength(1));
      expect(
        prompts.single.candidates
            .map((candidate) => candidate.startOffset)
            .toList(),
        [0, 1],
      );
      final unselected = await _applyToFreshRegistry(plan);
      expect(unselected.result.annotationCount, 0);
      expect(unselected.result.unmatchedAnnotationCount, 1);
      final selected = await _applyToFreshRegistry(
        plan.copyWith(
          annotationPlacementSelections: {
            importedAnnotationPlacementKey(0, 0): 1,
          },
        ),
      );
      expect(selected.result.annotationCount, 1);
      final scene = selected.workspace.scenes.single;
      final annotation = selected.marks
          .annotationsForScene('${selected.result.project.id}::${scene.id}')
          .single;
      expect(annotation.anchor.effectiveStart, 1);
    },
  );

  test(
    'duplicate chapter identity restores annotations, workbench data and outline state by manuscript path',
    () async {
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_export_fix_scene_path_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final sourceRegistry = createTestRegistry();
      addTearDown(sourceRegistry.disposeAll);
      final workspace = sourceRegistry.resolve<AppWorkspaceStore>();
      final draft = sourceRegistry.resolve<AppDraftStore>();
      final quickMarks = sourceRegistry.resolve<QuickMarkStore>();
      final subScenes = sourceRegistry.resolve<SubSceneStore>();
      workspace.createProject(projectName: '重名关联');
      final outlineA = workspace.createWorldNode(
        title: '甲细纲',
        type: '细纲',
        summary: '甲细纲内容',
      )!;
      final outlineB = workspace.createWorldNode(
        title: '乙细纲',
        type: '细纲',
        summary: '乙细纲内容',
      )!;
      final setting = workspace.createWorldNode(
        title: '港口',
        type: '设定',
        summary: '港口设定',
      )!;
      const bodyA = '甲说：“知道了。”\n甲点头。';
      const bodyB = '乙说：“明白了。”\n乙转身。';
      const quoteA = '知道了。';
      const quoteB = '明白了。';
      final startA = bodyA.indexOf(quoteA);
      final startB = bodyB.indexOf(quoteB);

      workspace.createScene(
        '重逢',
        chapterLabel: '第 1 章',
        volumeTitle: '第一卷',
        summary: '第一卷重逢摘要',
      );
      final sceneA = workspace.currentScene;
      workspace.setPinnedOutlineNodeId(sceneId: sceneA.id, nodeId: outlineA.id);
      workspace.setWorldNodeSceneLinked(
        nodeId: outlineA.id,
        sceneId: sceneA.id,
        linked: true,
      );
      workspace.setWorldNodeSceneLinked(
        nodeId: setting.id,
        sceneId: sceneA.id,
        linked: true,
      );
      await draft.updateTextAndPersist(bodyA);
      await quickMarks.addAnnotation(
        category: QuickMarkCategory.custom,
        documentText: bodyA,
        startOffset: startA,
        endOffset: startA + quoteA.length,
        note: '第一章批注',
      );
      await subScenes.addSubScene(
        title: '第一场',
        documentText: bodyA,
        startOffset: startA,
        endOffset: startA + quoteA.length,
      );

      workspace.createScene(
        '重逢',
        chapterLabel: '第 1 章',
        volumeTitle: '第一卷',
        summary: '第一卷重逢摘要二',
      );
      final sceneB = workspace.currentScene;
      workspace.setPinnedOutlineNodeId(sceneId: sceneB.id, nodeId: outlineB.id);
      workspace.setWorldNodeSceneLinked(
        nodeId: outlineB.id,
        sceneId: sceneB.id,
        linked: true,
      );
      await draft.updateTextAndPersist(bodyB);
      await quickMarks.addAnnotation(
        category: QuickMarkCategory.custom,
        documentText: bodyB,
        startOffset: startB,
        endOffset: startB + quoteB.length,
        note: '第二章批注',
      );
      await subScenes.addSubScene(
        title: '第二场',
        documentText: bodyB,
        startOffset: startB,
        endOffset: startB + quoteB.length,
      );

      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
        quickMarkStore: quickMarks,
        subSceneStore: subScenes,
      );
      final collected = collectImportFilesSync([exported.zipPath]);
      addTearDown(collected.cleanup);
      final manifest =
          jsonDecode(_extractedFileContent(collected, '作品结构.json'))
              as Map<String, Object?>;
      final manuscriptEntries = [
        for (final raw in manifest['files']! as List<Object?>)
          if (raw is Map && raw['role'] == 'manuscript') raw,
      ];
      final paths = [
        for (final entry in manuscriptEntries) entry['path']! as String,
      ];
      expect(paths, ['正文/第一卷/第01章_重逢.md', '正文/第一卷/第01章_重逢_2.md']);
      final states = (manifest['sceneStates']! as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(states.map((state) => state['manuscriptPath']).toList(), paths);
      expect(
        (states[0]['pinnedOutlineNode']! as Map<String, Object?>)['title'],
        '甲细纲',
      );
      expect(
        (states[1]['pinnedOutlineNode']! as Map<String, Object?>)['title'],
        '乙细纲',
      );
      final annotationJson =
          jsonDecode(_extractedFileContent(collected, '批注.json'))
              as Map<String, Object?>;
      final annotationScenes = (annotationJson['scenes']! as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(
        annotationScenes.map((scene) => scene['manuscriptPath']).toList(),
        paths,
      );
      final workbenchJson =
          jsonDecode(_extractedFileContent(collected, '工作台记录.json'))
              as Map<String, Object?>;
      final workbenchScenes = (workbenchJson['scenes']! as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(
        workbenchScenes.map((scene) => scene['manuscriptPath']).toList(),
        paths,
      );

      final plan = await prepareExternalImportFromPaths([exported.zipPath]);
      expect(
        plan.annotationScenes.map((scene) => scene.manuscriptPath).toList(),
        paths,
      );
      expect(
        plan.workbenchScenes.map((scene) => scene.manuscriptPath).toList(),
        paths,
      );
      expect(
        plan.sceneOutlineStates.map((state) => state.manuscriptPath).toList(),
        paths,
      );

      final targetRegistry = createTestRegistry();
      addTearDown(targetRegistry.disposeAll);
      final targetWorkspace = targetRegistry.resolve<AppWorkspaceStore>();
      final targetDraft = targetRegistry.resolve<AppDraftStore>();
      final targetMarks = targetRegistry.resolve<QuickMarkStore>();
      final targetSubScenes = targetRegistry.resolve<SubSceneStore>();
      final imported = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: targetWorkspace,
        draftStore: targetDraft,
        quickMarkStore: targetMarks,
        subSceneStore: targetSubScenes,
      );
      expect(imported.chapterCount, 2);
      expect(imported.annotationCount, 2);
      expect(imported.unmatchedAnnotationCount, 0);
      expect(targetWorkspace.scenes, hasLength(2));
      final targetA = targetWorkspace.scenes[0];
      final targetB = targetWorkspace.scenes[1];
      expect(targetA.id, isNot(targetB.id));
      final scopeA = '${imported.project.id}::${targetA.id}';
      final scopeB = '${imported.project.id}::${targetB.id}';
      expect(targetMarks.annotationsForScene(scopeA).single.note, '第一章批注');
      expect(targetMarks.annotationsForScene(scopeB).single.note, '第二章批注');
      expect(targetSubScenes.subScenesForScope(scopeA).single.title, '第一场');
      expect(targetSubScenes.subScenesForScope(scopeB).single.title, '第二场');
      final targetOutlineA = targetWorkspace.worldNodes.singleWhere(
        (node) => node.title == '甲细纲',
      );
      final targetOutlineB = targetWorkspace.worldNodes.singleWhere(
        (node) => node.title == '乙细纲',
      );
      final targetSetting = targetWorkspace.worldNodes.singleWhere(
        (node) => node.title == '港口',
      );
      expect(
        targetWorkspace.pinnedOutlineNodeIdForScene(targetA.id),
        targetOutlineA.id,
      );
      expect(
        targetWorkspace.pinnedOutlineNodeIdForScene(targetB.id),
        targetOutlineB.id,
      );
      expect(targetOutlineA.linkedSceneIds, contains(targetA.id));
      expect(targetOutlineA.linkedSceneIds, isNot(contains(targetB.id)));
      expect(targetOutlineB.linkedSceneIds, contains(targetB.id));
      expect(targetOutlineB.linkedSceneIds, isNot(contains(targetA.id)));
      expect(targetSetting.linkedSceneIds, contains(targetA.id));
      expect(targetSetting.linkedSceneIds, isNot(contains(targetB.id)));
      final bodies = [
        await targetDraft.readTextForScope(scopeA),
        await targetDraft.readTextForScope(scopeB),
      ];
      expect(bodies, [bodyA, bodyB]);
    },
  );

  test(
    'associations with missing or mismatched manuscript paths are skipped',
    () async {
      const body = '甲说：“知道了。”';
      const quote = '知道了。';
      final start = body.indexOf(quote);
      const outlineContent = '# 细纲\n\n## 甲细纲\n\n- 分类：细纲\n\n甲细纲内容';
      ImportedAnnotationRecord annotation(String note) =>
          ImportedAnnotationRecord(
            category: 'custom',
            note: note,
            status: 'open',
            quotedText: quote,
            startOffset: start,
            endOffset: start + quote.length,
            offsetReliable: true,
            createdAtMs: 1,
            updatedAtMs: 1,
          );
      ImportedSubSceneRecord subScene(String title) => ImportedSubSceneRecord(
        title: title,
        quotedText: quote,
        startOffset: start,
        endOffset: start + quote.length,
        createdAtMs: 1,
        updatedAtMs: 1,
        reviews: const [],
      );
      const outlineRef = ImportedWorldNodeRef(title: '甲细纲', type: '细纲');
      const chapterPath = '正文/第一卷/第01章_同名.md';
      final plan = ExternalImportPlan(
        bookTitle: '路径校验',
        items: [
          const ImportedDocumentItem(
            sourceName: '第01章 同名.md',
            content: '# 第01章 同名\n\n$body',
            role: ImportedDocumentRole.manuscript,
            exportedChapter: ParsedChapter(
              title: '同名',
              body: body,
              volumeTitle: '第一卷',
              chapterLabel: '第 1 章',
              sourcePath: chapterPath,
            ),
          ),
          const ImportedDocumentItem(
            sourceName: '细纲.md',
            content: outlineContent,
            role: ImportedDocumentRole.detailedOutline,
          ),
        ],
        annotationScenes: [
          ImportedSceneAnnotations(
            sceneTitle: '同名',
            chapterLabel: '第 1 章',
            volumeTitle: '第一卷',
            manuscriptPath: '',
            annotations: [annotation('无路径批注')],
          ),
          ImportedSceneAnnotations(
            sceneTitle: '同名',
            chapterLabel: '第 1 章',
            volumeTitle: '第一卷',
            manuscriptPath: '正文/不存在.md',
            annotations: [annotation('错路径批注')],
          ),
        ],
        workbenchScenes: [
          ImportedSceneWorkbenchData(
            sceneTitle: '同名',
            chapterLabel: '第 1 章',
            volumeTitle: '第一卷',
            manuscriptPath: '',
            subScenes: [subScene('无路径分场')],
            dialogueOverrides: const [],
          ),
          ImportedSceneWorkbenchData(
            sceneTitle: '同名',
            chapterLabel: '第 1 章',
            volumeTitle: '第一卷',
            manuscriptPath: '正文/不存在.md',
            subScenes: [subScene('错路径分场')],
            dialogueOverrides: const [],
          ),
        ],
        sceneOutlineStates: const [
          ImportedSceneOutlineState(
            sceneTitle: '同名',
            chapterLabel: '第 1 章',
            volumeTitle: '第一卷',
            manuscriptPath: '',
            pinnedOutlineNode: outlineRef,
            linkedWorldNodes: [outlineRef],
          ),
          ImportedSceneOutlineState(
            sceneTitle: '同名',
            chapterLabel: '第 1 章',
            volumeTitle: '第一卷',
            manuscriptPath: '正文/不存在.md',
            pinnedOutlineNode: outlineRef,
            linkedWorldNodes: [outlineRef],
          ),
        ],
      );
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      final marks = registry.resolve<QuickMarkStore>();
      final subScenes = registry.resolve<SubSceneStore>();
      final imported = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
        quickMarkStore: marks,
        subSceneStore: subScenes,
      );
      expect(imported.chapterCount, 1);
      expect(imported.annotationCount, 0);
      expect(imported.unmatchedAnnotationCount, 2);
      expect(imported.skippedAnnotationCount, 2);
      expect(imported.invalidAnnotationCount, 0);
      expect(imported.subSceneCount, 0);
      final scene = workspace.scenes.single;
      final scope = '${imported.project.id}::${scene.id}';
      expect(marks.annotationsForScene(scope), isEmpty);
      expect(subScenes.subScenesForScope(scope), isEmpty);
      expect(workspace.pinnedOutlineNodeIdForScene(scene.id), isNull);
      final outline = workspace.worldNodes.singleWhere(
        (node) => node.title == '甲细纲',
      );
      expect(outline.linkedSceneIds, isEmpty);
    },
  );

  test(
    'a missing manuscript path does not fall back to a unique title match',
    () async {
      const body = '唯一正文。';
      const outlineContent = '# 细纲\n\n## 甲细纲\n\n- 分类：细纲\n\n甲细纲内容';
      const plan = ExternalImportPlan(
        bookTitle: '缺失路径',
        items: [
          ImportedDocumentItem(
            sourceName: '第01章 唯一.md',
            content: '# 第01章 唯一\n\n$body',
            role: ImportedDocumentRole.manuscript,
            exportedChapter: ParsedChapter(
              title: '唯一',
              body: body,
              chapterLabel: '第 1 章',
              sourcePath: '正文/唯一.md',
            ),
          ),
          ImportedDocumentItem(
            sourceName: '细纲.md',
            content: outlineContent,
            role: ImportedDocumentRole.detailedOutline,
          ),
        ],
        annotationScenes: [
          ImportedSceneAnnotations(
            sceneTitle: '唯一',
            chapterLabel: '第 1 章',
            manuscriptPath: '正文/缺失.md',
            annotations: [
              ImportedAnnotationRecord(
                category: 'custom',
                note: '路径缺失批注',
                status: 'open',
                quotedText: '唯一正文',
                startOffset: 0,
                endOffset: 4,
                offsetReliable: true,
                createdAtMs: 1,
                updatedAtMs: 1,
              ),
            ],
          ),
        ],
        workbenchScenes: [
          ImportedSceneWorkbenchData(
            sceneTitle: '唯一',
            chapterLabel: '第 1 章',
            manuscriptPath: '正文/缺失.md',
            subScenes: [
              ImportedSubSceneRecord(
                title: '路径缺失分场',
                quotedText: '唯一正文',
                startOffset: 0,
                endOffset: 4,
                createdAtMs: 1,
                updatedAtMs: 1,
                reviews: [],
              ),
            ],
            dialogueOverrides: [],
          ),
        ],
        sceneOutlineStates: [
          ImportedSceneOutlineState(
            sceneTitle: '唯一',
            chapterLabel: '第 1 章',
            manuscriptPath: '正文/缺失.md',
            pinnedOutlineNode: ImportedWorldNodeRef(title: '甲细纲', type: '细纲'),
            linkedWorldNodes: [ImportedWorldNodeRef(title: '甲细纲', type: '细纲')],
          ),
        ],
      );
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      final marks = registry.resolve<QuickMarkStore>();
      final subScenes = registry.resolve<SubSceneStore>();
      final imported = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
        quickMarkStore: marks,
        subSceneStore: subScenes,
      );
      expect(imported.chapterCount, 1);
      expect(imported.annotationCount, 0);
      expect(imported.unmatchedAnnotationCount, 1);
      expect(imported.subSceneCount, 0);
      final scene = workspace.scenes.single;
      final scope = '${imported.project.id}::${scene.id}';
      expect(marks.annotationsForScene(scope), isEmpty);
      expect(subScenes.subScenesForScope(scope), isEmpty);
      expect(workspace.pinnedOutlineNodeIdForScene(scene.id), isNull);
      final outline = workspace.worldNodes.singleWhere(
        (node) => node.title == '甲细纲',
      );
      expect(outline.linkedSceneIds, isEmpty);
    },
  );

  test(
    'export unifies normalized volume names for folders, outline groups and metadata',
    () async {
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_export_fix_volume_key_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '卷名归一');
      workspace.createScene(
        '第一章',
        chapterLabel: '第 1 章',
        volumeTitle: '第3卷 七号坏批',
        summary: '第一章摘要',
      );
      final first = workspace.currentScene;
      await draft.updateTextAndPersist('第一章正文。');
      workspace.createScene(
        '第二章',
        chapterLabel: '第 2 章',
        volumeTitle: '第三卷 七号坏批',
        summary: '第二章摘要',
      );
      final second = workspace.currentScene;
      await draft.updateTextAndPersist('第二章正文。');
      final rawData = workspace.exportCurrentProjectJson();
      final projectId = workspace.currentProjectId;
      final rawScenes =
          (rawData['scenesByProject']! as Map<String, Object?>)[projectId]!
              as List<Object?>;
      (rawScenes[1]! as Map<String, Object?>)['volumeTitle'] = '第三卷 七号坏批';
      final rawStorage = InMemoryAppWorkspaceStorage();
      await rawStorage.save(rawData);
      final rawWorkspace = AppWorkspaceStore(storage: rawStorage);
      await Future<void>.delayed(Duration.zero);
      expect(rawWorkspace.scenes.map((scene) => scene.volumeTitle).toList(), [
        '第3卷 七号坏批',
        '第三卷 七号坏批',
      ]);

      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: rawWorkspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      expect(_centralDirectoryPaths(File(exported.zipPath)), [
        '卷名归一/大纲.md',
        '卷名归一/正文/第3卷 七号坏批/第一章.md',
        '卷名归一/正文/第3卷 七号坏批/第二章.md',
        '卷名归一/作品结构.json',
      ]);
      final collected = collectImportFilesSync([exported.zipPath]);
      addTearDown(collected.cleanup);
      final outline = _extractedFileContent(collected, '大纲.md');
      expect(outline, contains('### 第3卷 七号坏批'));
      expect(outline, isNot(contains('第三卷 七号坏批')));
      expect(RegExp('### 第3卷 七号坏批').allMatches(outline), hasLength(1));
      final manifest =
          jsonDecode(_extractedFileContent(collected, '作品结构.json'))
              as Map<String, Object?>;
      final manuscriptEntries = [
        for (final raw in manifest['files']! as List<Object?>)
          if (raw is Map && raw['role'] == 'manuscript') raw,
      ];
      expect(manuscriptEntries.map((entry) => entry['volume']).toList(), [
        '第3卷 七号坏批',
        '第3卷 七号坏批',
      ]);
      expect(manuscriptEntries.map((entry) => entry['path']).toList(), [
        '正文/第3卷 七号坏批/第一章.md',
        '正文/第3卷 七号坏批/第二章.md',
      ]);
      final plan = await prepareExternalImportFromPaths([exported.zipPath]);
      expect(
        plan.items
            .where((item) => item.role == ImportedDocumentRole.manuscript)
            .map((item) => item.chapters.single.volumeTitle)
            .toList(),
        ['第3卷 七号坏批', '第3卷 七号坏批'],
      );
      final importedRegistry = createTestRegistry();
      addTearDown(importedRegistry.disposeAll);
      final importedWorkspace = importedRegistry.resolve<AppWorkspaceStore>();
      final importedDraft = importedRegistry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: importedWorkspace,
        draftStore: importedDraft,
      );
      expect(
        importedWorkspace.scenes.map((scene) => scene.volumeTitle).toList(),
        ['第3卷 七号坏批', '第3卷 七号坏批'],
      );

      final subsetDir = Directory.systemTemp.createTempSync(
        'n0vel_export_fix_volume_subset_',
      );
      addTearDown(() => subsetDir.deleteSync(recursive: true));
      final subset = await exportProjectAsMarkdownZip(
        workspaceStore: rawWorkspace,
        draftStore: draft,
        outputDirectory: subsetDir,
        selectedSceneIds: {second.id},
      );
      expect(_centralDirectoryPaths(File(subset.zipPath)), [
        '卷名归一/大纲.md',
        '卷名归一/正文/第3卷 七号坏批/第二章.md',
        '卷名归一/作品结构.json',
      ]);
      final subsetCollected = collectImportFilesSync([subset.zipPath]);
      addTearDown(subsetCollected.cleanup);
      final subsetOutline = _extractedFileContent(subsetCollected, '大纲.md');
      expect(subsetOutline, contains('### 第3卷 七号坏批'));
      expect(subsetOutline, isNot(contains('第三卷 七号坏批')));
      final subsetPlan = await prepareExternalImportFromPaths([subset.zipPath]);
      expect(
        subsetPlan.items
            .where((item) => item.role == ImportedDocumentRole.manuscript)
            .single
            .chapters
            .single
            .volumeTitle,
        '第3卷 七号坏批',
      );
      expect(first.id, isNot(second.id));
    },
  );

  test(
    'empty catalog-only outline falls back to detailed outline for project summary',
    () async {
      const plan = ExternalImportPlan(
        bookTitle: '目录空回退',
        items: [
          ImportedDocumentItem(
            sourceName: '大纲.md',
            content: '# 大纲\n\n## 章节目录\n\n',
            role: ImportedDocumentRole.outline,
          ),
          ImportedDocumentItem(
            sourceName: '细纲.md',
            content: '# 细纲\n\n## 第1章 起航\n\n起航细纲内容。',
            role: ImportedDocumentRole.detailedOutline,
          ),
        ],
      );
      final applied = await _applyToFreshRegistry(plan);
      expect(applied.result.project.summary, contains('起航细纲内容。'));
      expect(
        applied.workspace.currentProjectOrNull?.summary,
        contains('起航细纲内容。'),
      );
    },
  );

  test(
    'chinese numeral formats thousand chapters with interleaved zeros and outline matches Roman Chapter I',
    () async {
      const chapters =
          <
            ({
              String source,
              String title,
              String label,
              String outlineTitle,
              String summary,
            })
          >[
            (
              source: '第1005章 起航.md',
              title: '第1005章 起航',
              label: '第 1005 章',
              outlineTitle: '第一千零五章 起航',
              summary: '一千零五摘要',
            ),
            (
              source: '第1010章 长路.md',
              title: '第1010章 长路',
              label: '第 1010 章',
              outlineTitle: '第一千零一十章 长路',
              summary: '一千零一十摘要',
            ),
            (
              source: '第1015章 渡口.md',
              title: '第1015章 渡口',
              label: '第 1015 章',
              outlineTitle: '第一千零一十五章 渡口',
              summary: '一千零一十五摘要',
            ),
            (
              source: '第1020章 雾夜.md',
              title: '第1020章 雾夜',
              label: '第 1020 章',
              outlineTitle: '第一千零二十章 雾夜',
              summary: '一千零二十摘要',
            ),
            (
              source: '第1099章 归帆.md',
              title: '第1099章 归帆',
              label: '第 1099 章',
              outlineTitle: '第一千零九十九章 归帆',
              summary: '一千零九十九摘要',
            ),
            (
              source: '第1100章 远港.md',
              title: '第1100章 远港',
              label: '第 1100 章',
              outlineTitle: '第一千一百章 远港',
              summary: '一千一百摘要',
            ),
          ];
      final plan = ExternalImportPlan(
        bookTitle: '章号匹配',
        items: [
          for (final chapter in chapters)
            ImportedDocumentItem(
              sourceName: chapter.source,
              content: '# ${chapter.title}\n\n正文。',
              role: ImportedDocumentRole.manuscript,
              exportedChapter: ParsedChapter(
                title: chapter.title,
                body: '正文。',
                chapterLabel: chapter.label,
                sourcePath: chapter.source,
              ),
            ),
          const ImportedDocumentItem(
            sourceName: 'Chapter I 起航.md',
            content: '# Chapter I 起航\n\n罗马正文。',
            role: ImportedDocumentRole.manuscript,
            exportedChapter: ParsedChapter(
              title: 'Chapter I 起航',
              body: '罗马正文。',
              chapterLabel: 'Chapter I',
              sourcePath: 'Chapter I 起航.md',
            ),
          ),
          ImportedDocumentItem(
            sourceName: '大纲.md',
            content:
                '# 大纲\n\n${chapters.map((chapter) => '- ${chapter.outlineTitle}：${chapter.summary}').join('\n')}\n- Chapter I 起航：罗马摘要',
            role: ImportedDocumentRole.outline,
          ),
        ],
      );
      final applied = await _applyToFreshRegistry(plan);
      expect(applied.result.chapterCount, chapters.length + 1);
      expect(applied.workspace.scenes.map((scene) => scene.summary).toList(), [
        for (final chapter in chapters) chapter.summary,
        '罗马摘要',
      ]);
    },
  );

  test(
    'markdown zip exports detailed outline file when only group nodes exist and splits slash paths consistently',
    () async {
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_export_fix_group_only_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '分组细纲');
      workspace.createWorldNode(
        title: '第一卷/海港',
        type: '细纲分组',
        summary: '海港分组说明。',
      );
      workspace.createWorldNode(
        title: '第一卷/海港/码头',
        type: '细纲分组',
        summary: '码头分组说明。',
      );

      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      expect(
        _centralDirectoryPaths(File(exported.zipPath)),
        contains('分组细纲/细纲.md'),
      );
      final collected = collectImportFilesSync([exported.zipPath]);
      addTearDown(collected.cleanup);
      final detailed = _extractedFileContent(collected, '细纲.md');
      expect(detailed, contains('## 第一卷'));
      expect(detailed, contains('### 海港'));
      expect(detailed, contains('#### 码头'));
      expect(detailed, contains('海港分组说明。'));
      expect(detailed, contains('码头分组说明。'));
      final manifest =
          jsonDecode(_extractedFileContent(collected, '作品结构.json'))
              as Map<String, Object?>;
      final detailedEntries = [
        for (final raw in manifest['files']! as List<Object?>)
          if (raw is Map && raw['role'] == 'detailedOutline') raw,
      ];
      expect(detailedEntries, hasLength(1));
      expect(detailedEntries.single['path'], '细纲.md');
      expect(detailedEntries.single['entryLevel'], 5);
    },
  );

  test(
    'detailed outline export keeps empty-summary groups and deduplicates multi-paragraph group notes',
    () async {
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_export_fix_group_edges_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '分组细纲边界');
      workspace.createWorldNode(
        title: '第一卷/海港',
        type: '细纲分组',
        summary: '第一段说明。\n\n第二段说明。',
      );
      workspace.createWorldNode(title: '第一卷/空组', type: '细纲分组', summary: '');
      workspace.createWorldNode(
        title: '第1章 码头',
        type: '细纲',
        summary: '码头正文摘要。\n- 分组：第一卷/海港\n- 分组说明：第一段说明。\n\n第二段说明。',
      );
      workspace.createWorldNode(
        title: '第2章 无组',
        type: '细纲',
        summary: '无组正文摘要。\n- 分组说明：不应导出的孤立说明',
      );

      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      final collected = collectImportFilesSync([exported.zipPath]);
      addTearDown(collected.cleanup);
      final detailed = _extractedFileContent(collected, '细纲.md');
      expect(detailed, contains('## 第一卷'));
      expect(detailed, contains('### 海港'));
      expect(detailed, contains('### 空组'));
      expect(RegExp('第一段说明。').allMatches(detailed).length, 1);
      expect(RegExp('第二段说明。').allMatches(detailed).length, 1);
      expect(detailed, contains('码头正文摘要。'));
      expect(detailed, contains('无组正文摘要。'));
      expect(detailed, isNot(contains('分组说明')));
      expect(detailed, isNot(contains('不应导出的孤立说明')));
    },
  );

  test(
    'applyExternalImportPlan preserves invalidAnnotationCount without quickMarkStore and counts explicit skips on missing scene',
    () async {
      const plan = ExternalImportPlan(
        bookTitle: '批注统计口径',
        items: [
          ImportedDocumentItem(
            sourceName: '第一章 存在.md',
            content: '# 第一章 存在\n\n正文。',
            role: ImportedDocumentRole.manuscript,
            exportedChapter: ParsedChapter(
              title: '第一章 存在',
              body: '正文。',
              chapterLabel: '第 1 章',
              sourcePath: '正文/存在.md',
            ),
          ),
        ],
        annotationScenes: [
          ImportedSceneAnnotations(
            sceneTitle: '缺失场景',
            chapterLabel: '第 9 章',
            manuscriptPath: '正文/缺失.md',
            annotations: [
              ImportedAnnotationRecord(
                category: 'custom',
                note: '显式跳过',
                status: 'open',
                quotedText: '正文',
                startOffset: 0,
                endOffset: 2,
                offsetReliable: true,
                createdAtMs: 1,
                updatedAtMs: 1,
              ),
              ImportedAnnotationRecord(
                category: 'custom',
                note: '未选择',
                status: 'open',
                quotedText: '正文',
                startOffset: 0,
                endOffset: 2,
                offsetReliable: true,
                createdAtMs: 1,
                updatedAtMs: 1,
              ),
            ],
          ),
        ],
        invalidAnnotationCount: 3,
        annotationPlacementSelections: {'0:0': null},
      );

      final withoutMarksRegistry = createTestRegistry();
      addTearDown(withoutMarksRegistry.disposeAll);
      final withoutMarks = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: withoutMarksRegistry.resolve<AppWorkspaceStore>(),
        draftStore: withoutMarksRegistry.resolve<AppDraftStore>(),
      );
      expect(withoutMarks.annotationCount, 0);
      expect(withoutMarks.invalidAnnotationCount, 3);

      final withMarks = await _applyToFreshRegistry(plan);
      expect(withMarks.result.annotationCount, 0);
      expect(withMarks.result.authorSkippedAnnotationCount, 1);
      expect(withMarks.result.unmatchedAnnotationCount, 1);
      expect(withMarks.result.invalidAnnotationCount, 3);
      expect(withMarks.result.skippedAnnotationCount, 5);
    },
  );
}

Future<
  ({
    ExternalImportResult result,
    AppWorkspaceStore workspace,
    AppDraftStore draft,
    QuickMarkStore marks,
  })
>
_applyToFreshRegistry(ExternalImportPlan plan) async {
  final registry = createTestRegistry();
  addTearDown(registry.disposeAll);
  final workspace = registry.resolve<AppWorkspaceStore>();
  final draft = registry.resolve<AppDraftStore>();
  final marks = registry.resolve<QuickMarkStore>();
  final result = await applyExternalImportPlan(
    plan: plan,
    workspaceStore: workspace,
    draftStore: draft,
    quickMarkStore: marks,
  );
  return (result: result, workspace: workspace, draft: draft, marks: marks);
}

class _ThrowingQuickMarkStorage implements QuickMarkStorage {
  @override
  void insert(QuickMarkAnnotation annotation) {
    throw StateError('批注写入失败');
  }

  @override
  List<QuickMarkAnnotation> load(String sceneScopeId) => const [];

  @override
  void update(QuickMarkAnnotation annotation) {}

  @override
  void remove(String sceneScopeId, String id) {}

  @override
  void clearProject(String projectId) {}
}

String _extractedFileContent(CollectedImportFiles collected, String name) {
  for (final file in collected.files) {
    if (file.uri.pathSegments.last == name) {
      return file.readAsStringSync();
    }
  }
  for (final directory in collected.tempDirectories) {
    for (final entity in directory.listSync(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is File && entity.uri.pathSegments.last == name) {
        return entity.readAsStringSync();
      }
    }
  }
  throw StateError('missing extracted file: $name');
}

List<String> _centralDirectoryPaths(File file) {
  final bytes = file.readAsBytesSync();
  final data = ByteData.sublistView(bytes);
  final end = bytes.length - 22;
  expect(data.getUint32(end, Endian.little), 0x06054b50);
  final count = data.getUint16(end + 10, Endian.little);
  var offset = data.getUint32(end + 16, Endian.little);
  final paths = <String>[];
  for (var i = 0; i < count; i++) {
    expect(data.getUint32(offset, Endian.little), 0x02014b50);
    final nameStart = offset + 46;
    final nameEnd = nameStart + data.getUint16(offset + 28, Endian.little);
    paths.add(utf8.decode(bytes.sublist(nameStart, nameEnd)));
    offset =
        nameEnd +
        data.getUint16(offset + 30, Endian.little) +
        data.getUint16(offset + 32, Endian.little);
  }
  return paths;
}

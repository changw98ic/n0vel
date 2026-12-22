import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/events/app_domain_events.dart';
import 'package:novel_writer/app/events/app_event_bus.dart';
import 'package:novel_writer/app/navigation/route_registration.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/import_export/data/external_document_importer.dart';
import 'package:novel_writer/features/import_export/data/import_export_progress.dart';
import 'package:novel_writer/features/import_export/data/local_file_picker.dart';
import 'package:novel_writer/features/import_export/data/markdown_zip_exporter.dart';
import 'package:novel_writer/features/import_export/data/standard_format_exporter.dart';
import 'package:novel_writer/features/import_export/presentation/external_import_preview_dialog.dart';
import 'package:novel_writer/features/import_export/presentation/project_import_export_page.dart';
import 'package:novel_writer/features/workbench/data/dialogue_speaker_store.dart';
import 'package:novel_writer/features/workbench/data/quick_mark_store.dart';
import 'package:novel_writer/features/workbench/data/sub_scene_store.dart';
import 'package:novel_writer/features/workbench/domain/chapter_sub_scene_models.dart';
import 'package:novel_writer/features/workbench/domain/dialogue_parser.dart';
import 'package:novel_writer/features/workbench/domain/quick_mark_models.dart';

import 'test_support/test_registry.dart';

void main() {
  tearDown(() {
    debugLocalFilePickerOverride = null;
    debugExportDirectoryPickerOverride = null;
  });

  test(
    'reports legacy payload losses and keeps valid workbench scenes',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_legacy_payload_');
      addTearDown(() => root.deleteSync(recursive: true));
      const body = '甲说：“知道了。”\n乙说：“知道了。”';
      _writeRelative(root, '正文/第一章 对白.md', body);
      _writeRelative(
        root,
        '作品结构.json',
        jsonEncode({
          'schemaVersion': 1,
          'files': [
            {
              'path': '正文/第一章 对白.md',
              'role': 'manuscript',
              'entryLevel': 1,
              'order': 1,
              'volume': '',
              'chapterLabel': '第 1 章',
              'title': '第一章 对白',
            },
          ],
          'sceneStates': [],
        }),
      );
      _writeRelative(
        root,
        '批注.json',
        jsonEncode({
          'schemaVersion': 1,
          'scenes': [
            {
              'sceneTitle': '第一章 对白',
              'chapterLabel': '第 1 章',
              'volumeTitle': '',
              'annotations': [
                {
                  'category': 'custom',
                  'note': '旧批注',
                  'status': 'open',
                  'quotedText': '知道了。',
                  'startOffset': 4,
                  'endOffset': 8,
                  'createdAtMs': 1,
                  'updatedAtMs': 1,
                },
              ],
            },
          ],
        }),
      );
      _writeRelative(
        root,
        '工作台记录.json',
        jsonEncode({
          'schemaVersion': 1,
          'scenes': [
            {
              'sceneTitle': '第一章 对白',
              'chapterLabel': '第 1 章',
              'volumeTitle': '',
              'manuscriptPath': '正文/第一章 对白.md',
              'subScenes': [
                {
                  'title': '开场',
                  'quotedText': '甲说：“知道了。”',
                  'startOffset': 0,
                  'endOffset': '甲说：“知道了。”'.length,
                  'createdAtMs': 1,
                  'updatedAtMs': 1,
                  'reviews': [],
                },
              ],
              'dialogueOverrides': [],
            },
            {
              'sceneTitle': '第二章 旧记录',
              'chapterLabel': '第 2 章',
              'volumeTitle': '',
              'subScenes': [],
              'dialogueOverrides': [
                {
                  'classification': 'spoken',
                  'speakerName': '白鸦',
                  'quotedText': '知道了。',
                  'startOffset': 0,
                  'endOffset': 4,
                  'updatedAtMs': 1,
                },
              ],
            },
          ],
        }),
      );

      final plan = await prepareExternalImportFromPaths([root.path]);
      expect(plan.chapterCount, 1);
      expect(plan.unreadableFiles, isEmpty);
      expect(plan.invalidAnnotationCount, 1);
      expect(plan.invalidSubSceneCount, 0);
      expect(plan.invalidReviewEntryCount, 0);
      expect(plan.invalidDialogueOverrideCount, 1);
      expect(plan.workbenchScenes, hasLength(1));

      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final result = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: registry.resolve<AppWorkspaceStore>(),
        draftStore: registry.resolve<AppDraftStore>(),
        quickMarkStore: registry.resolve<QuickMarkStore>(),
        subSceneStore: registry.resolve<SubSceneStore>(),
        dialogueSpeakerStore: registry.resolve<DialogueSpeakerStore>(),
      );
      expect(result.invalidAnnotationCount, 1);
      expect(result.invalidDialogueOverrideCount, 1);
      expect(result.annotationCount, 0);
      expect(result.subSceneCount, 1);
      expect(result.dialogueOverrideCount, 0);
    },
  );

  test(
    'keeps valid structure entries and reports unresolved structures',
    () async {
      final root = Directory.systemTemp.createTempSync(
        'n0vel_partial_structure_',
      );
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '正文/第一章 已声明.md', '# 第一章 已声明\n\n第一章正文。');
      _writeRelative(root, '正文/第二章 未声明.md', '# 第二章 未声明\n\n第二章正文。');
      _writeRelative(
        root,
        '作品结构.json',
        jsonEncode({
          'schemaVersion': 1,
          'files': [
            {
              'path': '正文/第一章 已声明.md',
              'role': 'manuscript',
              'entryLevel': 1,
              'order': 1,
              'volume': '第一卷',
              'chapterLabel': '第 1 章',
              'title': '第一章 已声明',
            },
            {
              'path': '正文/第二章 未声明.md',
              'role': 'manuscript',
              'entryLevel': 1,
              'order': 2,
            },
            '坏条目',
          ],
          'sceneStates': [
            {
              'sceneTitle': '第一章 已声明',
              'chapterLabel': '第 1 章',
              'volumeTitle': '第一卷',
              'manuscriptPath': '正文/第一章 已声明.md',
              'pinnedOutlineNode': null,
              'linkedWorldNodes': [],
            },
            {'sceneTitle': '不完整'},
          ],
        }),
      );

      final plan = await prepareExternalImportFromPaths([root.path]);
      expect(plan.unreadableFiles, isEmpty);
      expect(plan.unresolvedStructureCount, 3);
      expect(plan.chapterCount, 2);
      expect(plan.sceneOutlineStates, hasLength(1));
      expect(plan.sceneOutlineStates.single.manuscriptPath, '正文/第一章 已声明.md');
      final manuscriptItems = plan.items
          .where((item) => item.role == ImportedDocumentRole.manuscript)
          .toList();
      expect(manuscriptItems, hasLength(2));
      final declared = manuscriptItems.singleWhere(
        (item) => item.declaredChapterOrder == 1,
      );
      expect(declared.chapters.single.volumeTitle, '第一卷');
      expect(declared.chapters.single.chapterLabel, '第 1 章');
      expect(declared.chapters.single.title, '第一章 已声明');
      final inferred = manuscriptItems.singleWhere(
        (item) => item.declaredChapterOrder == null,
      );
      expect(inferred.chapters.single.title, '第二章 未声明');
    },
  );

  test(
    'reports unsupported structure manifest as unresolved without blocking import',
    () async {
      final root = Directory.systemTemp.createTempSync(
        'n0vel_unsupported_structure_',
      );
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '第一章.md', '正文内容。');
      _writeRelative(
        root,
        '作品结构.json',
        jsonEncode({'schemaVersion': 2, 'files': [], 'sceneStates': []}),
      );

      final plan = await prepareExternalImportFromPaths([root.path]);
      expect(plan.unreadableFiles, isEmpty);
      expect(plan.unresolvedStructureCount, 1);
      expect(plan.chapterCount, 1);
    },
  );

  test(
    'exports formatted Markdown zip and round-trips cleanly on re-import',
    () async {
      final exportDir = Directory.systemTemp.createTempSync('n0vel_zip_rt_');
      addTearDown(() => exportDir.deleteSync(recursive: true));

      final sourceRegistry = createTestRegistry();
      addTearDown(sourceRegistry.disposeAll);
      final sourceWorkspace = sourceRegistry.resolve<AppWorkspaceStore>();
      final sourceDraft = sourceRegistry.resolve<AppDraftStore>();

      sourceWorkspace.createProject(
        projectName: '暗港账本',
        genre: '悬疑',
        summary: '一场跨海追查账本的悬疑长篇。',
      );
      sourceWorkspace.createScene(
        '第一章 暗潮',
        chapterLabel: '第 1 章',
        summary: '验收章摘要：邮差发现缺页。',
      );
      sourceDraft.updateText('码头石阶发冷。\n\n海风卷起旧账页。');
      await sourceDraft.flushPersistence();

      sourceWorkspace.createScene(
        '第二章 船票',
        chapterLabel: '第 2 章',
        summary: '查找缺页来源。',
      );
      sourceDraft.updateText('印泥还未干透。');
      await sourceDraft.flushPersistence();

      final char1 = sourceWorkspace.createCharacter();
      sourceWorkspace.updateCharacter(
        characterId: char1.id,
        name: '林澄',
        role: '主角',
        summary: '海关巡查员，行事冷静。',
      );
      final world1 = sourceWorkspace.createWorldNode();
      sourceWorkspace.updateWorldNode(
        nodeId: world1!.id,
        title: '北栈房',
        type: '设定',
        summary: '旧港区的货物中转仓库。',
      );
      final beat1 = sourceWorkspace.createWorldNode();
      sourceWorkspace.updateWorldNode(
        nodeId: beat1!.id,
        title: '第一幕',
        type: '细纲',
        summary: '码头接头与船票线索。',
      );

      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: sourceWorkspace,
        draftStore: sourceDraft,
        outputDirectory: exportDir,
      );

      expect(File(exported.zipPath).existsSync(), isTrue);
      expect(exported.chapterCount, 2);
      expect(exported.characterCount, 1);
      expect(exported.worldNodeCount, 2);

      final plan = await prepareExternalImportFromPaths([exported.zipPath]);
      expect(plan.bookTitle, '暗港账本');
      expect(plan.chapterCount, 2);
      expect(plan.characterCount, 1);
      expect(plan.worldSettingCount, 1);
      expect(plan.outlineCount, 2);

      final targetRegistry = createTestRegistry();
      addTearDown(targetRegistry.disposeAll);
      final targetWorkspace = targetRegistry.resolve<AppWorkspaceStore>();
      final targetDraft = targetRegistry.resolve<AppDraftStore>();

      final imported = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: targetWorkspace,
        draftStore: targetDraft,
      );

      expect(imported.project.title, '暗港账本');
      expect(imported.chapterCount, 2);
      expect(imported.characterCount, 1);
      expect(imported.worldNodeCount, 2);
      expect(targetWorkspace.scenes.map((s) => s.title).toList(), [
        '第一章 暗潮',
        '第二章 船票',
      ]);
      expect(targetWorkspace.scenes.map((s) => s.summary).toList(), [
        '验收章摘要：邮差发现缺页。',
        '查找缺页来源。',
      ]);
      final ch1Text = await targetDraft.readTextForScope(
        '${imported.project.id}::${targetWorkspace.scenes[0].id}',
      );
      final ch2Text = await targetDraft.readTextForScope(
        '${imported.project.id}::${targetWorkspace.scenes[1].id}',
      );
      expect(ch1Text, contains('码头石阶发冷'));
      expect(ch2Text, contains('印泥还未干透'));
    },
  );

  test('splits standard exported markdown sections automatically', () async {
    final dir = Directory.systemTemp.createTempSync('n0vel_md_split_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/第01章_月潮.md');
    file.writeAsStringSync('''
## 大纲
港口失踪案。

## 角色
### 林澄
主角。

## 世界观
### 旧港
雾气终年不散。

## 正文
第一章 起雾
海面一片寂静。
''');

    final inputs = [file];
    for (final name in ['chapters', '正文']) {
      final subdirectory = Directory('${dir.path}/$name')..createSync();
      inputs.add(await file.copy('${subdirectory.path}/第01章_月潮.md'));
    }
    for (final input in inputs) {
      final plan = await prepareExternalImportFromFiles([input]);
      expect(plan.items, hasLength(4), reason: input.path);
      expect(plan.chapterCount, 1);
      expect(plan.characterCount, 1);
      expect(plan.worldSettingCount, 1);
      expect(plan.outlineCount, 1);
    }
  });

  test(
    'preserves chapter bytes and central-directory order in ZIP exports',
    () async {
      final directory = Directory.systemTemp.createTempSync('n0vel_zip_prose_');
      addTearDown(() => directory.deleteSync(recursive: true));
      final registry = createTestRegistry();
      addTearDown(registry.shutdown);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '章序');
      workspace.createCharacter(name: '阿岚');
      workspace.createWorldNode(title: '开场', type: '细纲');
      workspace.createWorldNode(title: '旧港', type: '设定');
      final chapters = List.generate(32, (i) => i + 1);
      final bodies = <int, String>{};
      for (final chapter in chapters) {
        workspace.createScene('旧港 $chapter', chapterLabel: '第 $chapter 章');
        final body = chapter == 16
            ? '\u3000\u3000旧港。\n\n\n  两枚船票。\r\n\r\n第二节 线索\n\n尾声。  \n\n'
            : '正文 $chapter。';
        bodies[chapter] = body;
        await draft.updateTextAndPersist(body);
      }
      final scenes = workspace.scenes;
      final sha256 = Sha256();
      for (final selection in [
        [1, 16, 32],
        chapters,
      ]) {
        final result = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: directory,
          selectedSceneIds: selection == chapters
              ? null
              : {
                  for (final number in selection.reversed)
                    scenes[number - 1].id,
                },
        );
        expect(_centralDirectoryPaths(File(result.zipPath)), [
          '章序/大纲.md',
          '章序/人物设定.md',
          '章序/细纲.md',
          '章序/设定资料.md',
          for (final number in selection)
            '章序/正文/第${number.toString().padLeft(2, '0')}章_旧港 $number.md',
          '章序/作品结构.json',
        ]);
        final plan = await prepareExternalImportFromPaths([result.zipPath]);
        final imported = createTestRegistry();
        addTearDown(imported.shutdown);
        final restoredWorkspace = imported.resolve<AppWorkspaceStore>();
        final restoredDraft = imported.resolve<AppDraftStore>();
        final restored = await applyExternalImportPlan(
          plan: plan,
          workspaceStore: restoredWorkspace,
          draftStore: restoredDraft,
        );
        expect(restored.chapterCount, selection.length);
        for (final (index, number) in selection.indexed) {
          final scene = restoredWorkspace.scenes[index];
          expect(scene.title, '旧港 $number');
          final body = await restoredDraft.readTextForScope(
            '${restored.project.id}::${scene.id}',
          );
          expect(
            await sha256.hash(utf8.encode(body)),
            await sha256.hash(utf8.encode(bodies[number]!)),
          );
        }
      }
    },
  );

  test(
    'handles real-world markdown chapters with YAML frontmatter, 制卡 filename, and prose starting with 第三节',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_real_edge_');
      addTearDown(() => dir.deleteSync(recursive: true));

      File('${dir.path}/作品信息.md').writeAsStringSync('''
---
version: 1
events:
  - id: 1
---
**状态**：连载中
''');
      File('${dir.path}/第08章_制卡.md').writeAsStringSync('周烬拿起刻刀，开始制作第一张蓝盐卡。');
      File('${dir.path}/第24章_绝杀.md').writeAsStringSync('''
# 第二十四章 绝杀

雨水砸在石棉瓦上。

第三节脊骨一暖，方才过载震得发麻的手腕转眼松快了大半。
''');

      final plan = await prepareExternalImportFromPaths([dir.path]);
      expect(plan.outlineCount, 1);
      expect(plan.characterCount, 0);
      expect(plan.chapterCount, 2);
      final manuscriptItems = plan.items
          .where((item) => item.role == ImportedDocumentRole.manuscript)
          .toList();
      expect(manuscriptItems.first.chapters.single.title, '第08章 制卡');
      expect(manuscriptItems.last.chapters, hasLength(1));
      expect(manuscriptItems.last.chapters.single.title, '第二十四章 绝杀');
      expect(
        plan.items
            .firstWhere((item) => item.role == ImportedDocumentRole.outline)
            .content,
        isNot(contains('version: 1')),
      );
    },
  );

  testWidgets(
    'simplified import/export page hides internal package UI and exports/imports zip',
    (tester) async {
      registerAppRoutes();
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final exportDir = Directory.systemTemp.createTempSync('n0vel_ui_exp_');
      addTearDown(() => exportDir.deleteSync(recursive: true));
      debugExportDirectoryPickerOverride = () async => exportDir.path;

      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '雾港笔记', summary: '港口探案。');
      workspace.createScene('第一章 雾起', chapterLabel: '第 1 章');
      draft.updateText('码头钟声响起。');
      await draft.flushPersistence();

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

      expect(find.textContaining('工程包'), findsNothing);
      expect(find.textContaining('开发中'), findsNothing);
      expect(find.textContaining('manifest'), findsNothing);

      await tester.tap(find.byKey(ProjectImportExportPage.exportZipButtonKey));
      await tester.pumpAndSettle();

      final exportedZip = File('${exportDir.path}/雾港笔记-导出.zip');
      expect(exportedZip.existsSync(), isTrue);

      debugLocalFilePickerOverride = ({required bool pickFolder}) async => [
        exportedZip.path,
      ];
      await tester.tap(
        find.byKey(const ValueKey<String>('external-import-pick-files')),
      );
      await tester.pumpAndSettle();

      expect(find.text('导入预览与分类确认'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('external-import-confirm-button')),
      );
      await tester.pumpAndSettle();

      expect(workspace.projects, hasLength(2));
    },
  );

  test(
    'round-trips all character and world node fields without collapsing and avoids duplicate chapter prefixes',
    () async {
      final exportDir = Directory.systemTemp.createTempSync('n0vel_fields_rt_');
      addTearDown(() => exportDir.deleteSync(recursive: true));

      final sourceRegistry = createTestRegistry();
      addTearDown(sourceRegistry.disposeAll);
      final sourceWorkspace = sourceRegistry.resolve<AppWorkspaceStore>();
      final sourceDraft = sourceRegistry.resolve<AppDraftStore>();

      sourceWorkspace.createProject(
        projectName: '雾港档案',
        genre: '硬核推理',
        summary: '围绕旧港账簿展开的调查。',
      );
      sourceWorkspace.createScene('第01章 起雾', chapterLabel: '第 1 章');
      sourceDraft.updateText('第一章正文标记。');
      await sourceDraft.flushPersistence();

      sourceWorkspace.createScene('第二章 暗潮', chapterLabel: '第 2 章');
      sourceDraft.updateText('第二章正文标记。');
      await sourceDraft.flushPersistence();

      sourceWorkspace.createScene('尾声', chapterLabel: '第 3 章');
      sourceDraft.updateText('第三章正文标记。');
      await sourceDraft.flushPersistence();

      sourceWorkspace.createCharacter(
        name: '林澄',
        role: '海关稽查员',
        summary: '冷静敏锐，善查账目。',
        need: '查明失踪的关税总账',
        note: '左腕旧伤\n畏寒忌湿',
        referenceSummary: '主线核心视角人物',
      );
      sourceWorkspace.createWorldNode(
        title: '北栈房',
        type: '地点',
        location: '旧港区北端',
        summary: '百年砖木货栈。',
        ruleSummary: '子夜后禁止提灯入库',
        detail: '一层堆盐袋。\n地下暗窖藏有旧海图。',
        referenceSummary: '第一卷主要案发现场',
      );

      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: sourceWorkspace,
        draftStore: sourceDraft,
        outputDirectory: exportDir,
      );

      final collected = collectImportFilesSync([exported.zipPath]);
      addTearDown(collected.cleanup);
      final fileNames = collected.files
          .map((f) => f.uri.pathSegments.last)
          .toList();
      expect(fileNames, contains('第01章 起雾.md'));
      expect(fileNames, contains('第二章 暗潮.md'));
      expect(fileNames, contains('第03章_尾声.md'));
      expect(fileNames.any((n) => n.contains('第01章_第01章')), isFalse);
      expect(fileNames.any((n) => n.contains('第02章_第二章')), isFalse);

      final worldFile = collected.files.firstWhere(
        (f) => f.uri.pathSegments.last == '设定资料.md',
      );
      final worldMarkdown = worldFile.readAsStringSync();
      expect(worldMarkdown, contains('地下暗窖藏有旧海图'));
      expect(worldMarkdown, contains('子夜后禁止提灯入库'));

      final outlineFile = collected.files.firstWhere(
        (f) => f.uri.pathSegments.last == '大纲.md',
      );
      final outlineMarkdown = outlineFile.readAsStringSync();
      expect(outlineMarkdown, isNot(contains('第01章 第01章')));
      expect(outlineMarkdown, isNot(contains('第02章 第二章')));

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
      expect(imported.project.genre, '硬核推理');
      expect(targetWorkspace.scenes.map((s) => s.title).toList(), [
        '第01章 起雾',
        '第二章 暗潮',
        '尾声',
      ]);

      final character = targetWorkspace.characters.single;
      expect(character.name, '林澄');
      expect(character.role, '海关稽查员');
      expect(character.summary, '冷静敏锐，善查账目。');
      expect(character.need, '查明失踪的关税总账');
      expect(character.note, '左腕旧伤\n畏寒忌湿');
      expect(character.referenceSummary, '主线核心视角人物');

      final world = targetWorkspace.worldNodes.single;
      expect(world.title, '北栈房');
      expect(world.type, '地点');
      expect(world.location, '旧港区北端');
      expect(world.summary, '百年砖木货栈。');
      expect(world.ruleSummary, '子夜后禁止提灯入库');
      expect(world.detail, '一层堆盐袋。\n地下暗窖藏有旧海图。');
      expect(world.referenceSummary, '第一卷主要案发现场');
    },
  );

  test(
    'supports single-chapter and non-contiguous selected-chapter exports',
    () async {
      final exportDir = Directory.systemTemp.createTempSync('n0vel_scope_exp_');
      addTearDown(() => exportDir.deleteSync(recursive: true));

      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();

      workspace.createProject(projectName: '三章测试', summary: '测试范围导出。');
      workspace.createScene('第一章 甲', chapterLabel: '第 1 章');
      final ch1 = workspace.currentSceneOrNull!;
      draft.updateText('ALPHA_MARKER_1');
      await draft.flushPersistence();

      workspace.createScene('第二章 乙', chapterLabel: '第 2 章');
      final ch2 = workspace.currentSceneOrNull!;
      draft.updateText('BETA_MARKER_2');
      await draft.flushPersistence();

      workspace.createScene('第三章 丙', chapterLabel: '第 3 章');
      final ch3 = workspace.currentSceneOrNull!;
      draft.updateText('GAMMA_MARKER_3');
      await draft.flushPersistence();

      final singleMd = await exportProjectAsSingleFile(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
        format: StandardExportFormat.markdown,
        mode: StandardExportMode.manuscript,
        selectedSceneIds: {ch2.id},
      );
      final singleTxt = await exportProjectAsSingleFile(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
        format: StandardExportFormat.plainText,
        mode: StandardExportMode.manuscript,
        selectedSceneIds: {ch2.id},
      );
      expect(singleMd.readAsStringSync(), contains('BETA_MARKER_2'));
      expect(singleMd.readAsStringSync(), isNot(contains('ALPHA_MARKER_1')));
      expect(singleMd.readAsStringSync(), isNot(contains('GAMMA_MARKER_3')));
      expect(singleTxt.readAsStringSync(), contains('BETA_MARKER_2'));
      expect(singleTxt.readAsStringSync(), isNot(contains('ALPHA_MARKER_1')));
      expect(singleTxt.readAsStringSync(), isNot(contains('GAMMA_MARKER_3')));

      final subsetZip = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
        selectedSceneIds: {ch1.id, ch3.id},
      );
      expect(subsetZip.chapterCount, 2);

      final reimportPlan = await prepareExternalImportFromPaths([
        subsetZip.zipPath,
      ]);
      expect(reimportPlan.chapterCount, 2);
      final chapterBodies = reimportPlan.items
          .where((item) => item.role == ImportedDocumentRole.manuscript)
          .expand((item) => item.chapters)
          .map((c) => c.body)
          .join('\n');
      expect(chapterBodies, contains('ALPHA_MARKER_1'));
      expect(chapterBodies, contains('GAMMA_MARKER_3'));
      expect(chapterBodies, isNot(contains('BETA_MARKER_2')));
    },
  );

  test(
    'keeps only selected chapters in the ZIP outline after re-import',
    () async {
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_outline_scope_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();

      const synopsis = '三位抄书人调查一份旧案卷。';
      const chapters = [
        ('第一章 来信', '发现无名信件。'),
        ('第二章 密钥', '解开档案暗格。'),
        ('第三章 旧案', '找到案件卷宗。'),
      ];
      final catalog = chapters.map(
        (chapter) => '- ${chapter.$1}：${chapter.$2}',
      );
      final original = workspace.createProject(
        projectName: '抄书人',
        genre: '悬疑',
        summary: '$synopsis\n\n## 章节目录\n\n${catalog.join('\n')}',
      );
      for (final (title, summary) in chapters) {
        workspace.createScene(title, summary: summary);
      }

      final fullZip = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      final imported = await applyExternalImportPlan(
        plan: await prepareExternalImportFromPaths([fullZip.zipPath]),
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(imported.project.summary, synopsis);
      expect(
        workspace.scenes.map((scene) => scene.summary),
        chapters.map((c) => c.$2),
      );

      for (final project in [original, imported.project]) {
        workspace.openProject(project.id);
        final scenes = workspace.scenes;
        final subsetZip = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
          selectedSceneIds: {scenes[0].id, scenes[2].id},
        );
        final plan = await prepareExternalImportFromPaths([subsetZip.zipPath]);
        final outline = plan.items.singleWhere(
          (item) => item.role == ImportedDocumentRole.outline,
        );
        expect(outline.content.trim(), '''
# 抄书人

- 题材：悬疑

$synopsis

## 章节目录

- 第一章 来信：发现无名信件。
- 第三章 旧案：找到案件卷宗。''');
      }
    },
  );

  testWidgets(
    'surfaces picker ProcessException in UI and allows manual export directory fallback',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_manual_dir_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));

      debugExportDirectoryPickerOverride = () async =>
          throw const ProcessException('zenity', [
            '--file-selection',
          ], 'No such file or directory');

      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '无弹窗测试', summary: '测试回退。');
      workspace.createScene('第一章 测试', chapterLabel: '第 1 章');
      draft.updateText('正文内容。');
      await draft.flushPersistence();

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

      await tester.tap(find.byKey(ProjectImportExportPage.exportZipButtonKey));
      await tester.pumpAndSettle();
      expect(find.textContaining('导出压缩包失败'), findsOneWidget);
      expect(find.textContaining('zenity'), findsOneWidget);

      await tester.enterText(
        find.byKey(ProjectImportExportPage.exportOutputDirectoryFieldKey),
        exportDir.path,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ProjectImportExportPage.exportZipButtonKey));
      await tester.pumpAndSettle();

      expect(File('${exportDir.path}/无弹窗测试-导出.zip').existsSync(), isTrue);
      expect(find.textContaining('已导出《无弹窗测试》压缩包'), findsOneWidget);
    },
  );

  test(
    'preserves custom character and world sections on import and export',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_custom_fields_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final peopleFile = File('${dir.path}/人物设定.md');
      peopleFile.writeAsStringSync('''
### 林小满

喜欢画画。

#### 备注

保留标记A。

#### 说话习惯

保留标记B。

### 陈铁

保留标记C。
''');
      final worldFile = File('${dir.path}/设定资料.md');
      worldFile.writeAsStringSync('''
### 旧港

雾港终年有雾。

#### 禁忌

夜里不能提灯入港。
''');

      final plan = await prepareExternalImportFromFiles([
        peopleFile,
        worldFile,
      ]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      final result = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(result.characterCount, 2);
      final characters = {
        for (final character in workspace.characters) character.name: character,
      };
      expect(characters['林小满']!.note, contains('保留标记A'));
      expect(characters['林小满']!.summary, contains('喜欢画画'));
      expect(characters['林小满']!.summary, contains('说话习惯'));
      expect(characters['林小满']!.summary, contains('保留标记B'));
      expect(characters['陈铁']!.summary, contains('保留标记C'));
      final world = workspace.worldNodes.single;
      expect(world.title, '旧港');
      expect(world.summary, contains('雾港终年有雾'));
      expect(world.summary, contains('禁忌'));
      expect(world.summary, contains('夜里不能提灯入港'));

      final exportDir = Directory.systemTemp.createTempSync('n0vel_custom_rt_');
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      final reimportPlan = await prepareExternalImportFromPaths([
        exported.zipPath,
      ]);
      final targetRegistry = createTestRegistry();
      addTearDown(targetRegistry.disposeAll);
      await applyExternalImportPlan(
        plan: reimportPlan,
        workspaceStore: targetRegistry.resolve<AppWorkspaceStore>(),
        draftStore: targetRegistry.resolve<AppDraftStore>(),
      );
      final restored = targetRegistry.resolve<AppWorkspaceStore>();
      final restoredNames = {
        for (final character in restored.characters) character.name: character,
      };
      expect(restoredNames['林小满']!.summary, contains('保留标记B'));
      expect(restoredNames['林小满']!.note, contains('保留标记A'));
    },
  );

  test(
    'keeps character cards within their own heading boundaries across round trips',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_card_bounds_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final source = File('${dir.path}/人物设定.md');
      source.writeAsStringSync('''
# 人物设定

### 甲甲

甲守东门。

### 乙乙

乙守西门。

### 丙丙

丙守北门。
''');
      final plan = await prepareExternalImportFromFiles([source]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      final characters = {
        for (final character in workspace.characters) character.name: character,
      };
      expect(characters.keys, unorderedEquals(['甲甲', '乙乙', '丙丙']));
      expect(characters['甲甲']!.summary, contains('甲守东门'));
      expect(characters['甲甲']!.summary, isNot(contains('乙守西门')));
      expect(characters['甲甲']!.summary, isNot(contains('丙守北门')));
      expect(characters['乙乙']!.summary, contains('乙守西门'));
      expect(characters['乙乙']!.summary, isNot(contains('丙守北门')));
      expect(characters['丙丙']!.summary, contains('丙守北门'));

      var currentWorkspace = workspace;
      var currentDraft = draft;
      for (var round = 0; round < 2; round++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_card_bounds_export_',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: currentWorkspace,
          draftStore: currentDraft,
          outputDirectory: exportDir,
        );
        final reimportPlan = await prepareExternalImportFromPaths([
          exported.zipPath,
        ]);
        final characterContent = reimportPlan.items
            .where((item) => item.role == ImportedDocumentRole.characterSetting)
            .single
            .content;
        expect(
          RegExp(r'^### ', multiLine: true).allMatches(characterContent).length,
          3,
        );
        final nextRegistry = createTestRegistry();
        addTearDown(nextRegistry.disposeAll);
        currentWorkspace = nextRegistry.resolve<AppWorkspaceStore>();
        currentDraft = nextRegistry.resolve<AppDraftStore>();
        await applyExternalImportPlan(
          plan: reimportPlan,
          workspaceStore: currentWorkspace,
          draftStore: currentDraft,
        );
        final restored = {
          for (final character in currentWorkspace.characters)
            character.name: character,
        };
        expect(restored.keys, unorderedEquals(['甲甲', '乙乙', '丙丙']));
        expect(restored['甲甲']!.summary, contains('甲守东门'));
        expect(restored['甲甲']!.summary, isNot(contains('乙守西门')));
        expect(restored['乙乙']!.summary, contains('乙守西门'));
        expect(restored['乙乙']!.summary, isNot(contains('丙守北门')));
        expect(restored['丙丙']!.summary, contains('丙守北门'));
      }
    },
  );

  test(
    'keeps world preamble and parent section notes through round trips',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_world_bounds_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final source = File('${dir.path}/设定资料.md');
      source.writeAsStringSync('''
# 设定资料

红石是旧港的矿脉。

## 新港

白天不亮灯。

### 铜灯

铜灯挂在码头。

### 灰石街

灰石街只在雨夜出现。
''');
      final plan = await prepareExternalImportFromFiles([source]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      final world = {for (final node in workspace.worldNodes) node.title: node};
      expect(world.keys, unorderedEquals(['设定资料', '铜灯', '灰石街']));
      expect(world['设定资料']!.summary, contains('红石是旧港的矿脉'));
      expect(world['设定资料']!.summary, isNot(contains('白天不亮灯')));
      expect(
        world['铜灯']!.summary,
        allOf(contains('分组：新港'), contains('分组说明：白天不亮灯'), contains('铜灯挂在码头')),
      );
      expect(world['铜灯']!.summary, isNot(contains('灰石街')));
      expect(
        world['灰石街']!.summary,
        allOf(contains('分组：新港'), contains('分组说明：白天不亮灯'), contains('灰石街只在雨夜出现')),
      );

      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_world_bounds_export_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      final reimportPlan = await prepareExternalImportFromPaths([
        exported.zipPath,
      ]);
      final worldContent = reimportPlan.items
          .where((item) => item.role == ImportedDocumentRole.worldSetting)
          .single
          .content;
      for (final marker in ['红石是旧港的矿脉', '铜灯挂在码头', '灰石街只在雨夜出现']) {
        expect(
          RegExp(RegExp.escape(marker)).allMatches(worldContent).length,
          1,
          reason: '$marker 应在导出文件中恰好出现一次',
        );
      }
      expect(
        RegExp('白天不亮灯').allMatches(worldContent).length,
        2,
        reason: '上级说明应关联到两个下级规则',
      );
      final targetRegistry = createTestRegistry();
      addTearDown(targetRegistry.disposeAll);
      final targetWorkspace = targetRegistry.resolve<AppWorkspaceStore>();
      final targetDraft = targetRegistry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: reimportPlan,
        workspaceStore: targetWorkspace,
        draftStore: targetDraft,
      );
      final restored = {
        for (final node in targetWorkspace.worldNodes) node.title: node,
      };
      expect(restored.keys, unorderedEquals(['设定资料', '铜灯', '灰石街']));
      expect(restored['设定资料']!.summary, contains('红石是旧港的矿脉'));
      expect(
        restored['铜灯']!.summary,
        allOf(contains('分组说明：白天不亮灯'), contains('铜灯挂在码头')),
      );
      expect(
        restored['灰石街']!.summary,
        allOf(contains('分组说明：白天不亮灯'), contains('灰石街只在雨夜出现')),
      );
    },
  );

  test(
    'moves character notes outside tables into supplemental world data through round trips',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_char_supplement_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/人物志.md');
      file.writeAsStringSync('''
# 人物志

表外说明：本册阶段档案只记到第三卷。

| 姓名 | 身份 | 性格 |
| --- | --- | --- |
| 周烬 | 师父 | 沉静克制 |
''');
      final plan = await prepareExternalImportFromFiles([file]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      final result = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(result.characterCount, 1);
      expect(result.worldNodeCount, 1);
      expect(workspace.characters.map((c) => c.name).toList(), ['周烬']);
      final supplement = workspace.worldNodes.single;
      expect(supplement.title, '人物志');
      expect(supplement.type, '补充资料');
      expect(supplement.summary, contains('表外说明：本册阶段档案只记到第三卷'));

      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_char_supplement_export_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      final reimportPlan = await prepareExternalImportFromPaths([
        exported.zipPath,
      ]);
      final targetRegistry = createTestRegistry();
      addTearDown(targetRegistry.disposeAll);
      final targetWorkspace = targetRegistry.resolve<AppWorkspaceStore>();
      final targetDraft = targetRegistry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: reimportPlan,
        workspaceStore: targetWorkspace,
        draftStore: targetDraft,
      );
      expect(targetWorkspace.characters.map((c) => c.name).toList(), ['周烬']);
      final restoredSupplement = targetWorkspace.worldNodes.single;
      expect(restoredSupplement.title, '人物志');
      expect(restoredSupplement.type, '补充资料');
      expect(restoredSupplement.summary, contains('表外说明：本册阶段档案只记到第三卷'));
    },
  );

  test(
    'merges only the same-name character archives chosen by the author',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_char_merge_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final first = File('${dir.path}/人物志第一卷.md')
        ..writeAsStringSync('''
### 林小满

第一卷：刚到渡口。

- 定位：学徒

### 周烬

第一卷：还没收徒。

- 定位：铁匠
''');
      final second = File('${dir.path}/人物志第二卷.md')
        ..writeAsStringSync('''
### 林小满

第二卷：独当一面。

- 定位：画师

### 周烬

第二卷：收起刻刀。

- 定位：师父
''');
      final plan = await prepareExternalImportFromFiles([first, second]);
      final groups = plan.duplicateCharacterGroups;
      expect(groups.map((group) => group.name).toList(), ['林小满', '周烬']);
      expect(groups.map((group) => group.entryCount).toList(), [2, 2]);
      expect(groups.first.sourceNames, ['人物志第一卷.md', '人物志第二卷.md']);

      final separateRegistry = createTestRegistry();
      addTearDown(separateRegistry.disposeAll);
      final separateWorkspace = separateRegistry.resolve<AppWorkspaceStore>();
      final separateResult = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: separateWorkspace,
        draftStore: separateRegistry.resolve<AppDraftStore>(),
      );
      expect(separateResult.characterCount, 4);
      expect(
        separateWorkspace.characters.where((c) => c.name == '林小满'),
        hasLength(2),
      );

      final mergedRegistry = createTestRegistry();
      addTearDown(mergedRegistry.disposeAll);
      final mergedWorkspace = mergedRegistry.resolve<AppWorkspaceStore>();
      final mergedPlan = ExternalImportPlan(
        bookTitle: plan.bookTitle,
        items: plan.items,
        unreadableFiles: plan.unreadableFiles,
        annotationScenes: plan.annotationScenes,
        workbenchScenes: plan.workbenchScenes,
        mergeDuplicateCharacters: const {'林小满'},
      );
      final mergedResult = await applyExternalImportPlan(
        plan: mergedPlan,
        workspaceStore: mergedWorkspace,
        draftStore: mergedRegistry.resolve<AppDraftStore>(),
      );
      expect(mergedResult.characterCount, 3);
      expect(
        mergedWorkspace.characters.where((c) => c.name == '林小满'),
        hasLength(1),
      );
      expect(
        mergedWorkspace.characters.where((c) => c.name == '周烬'),
        hasLength(2),
      );
      final lin = mergedWorkspace.characters.singleWhere(
        (c) => c.name == '林小满',
      );
      expect(lin.summary, contains('第一卷：刚到渡口'));
      expect(lin.summary, contains('第二卷：独当一面'));
      expect(lin.role, contains('学徒'));
      expect(lin.role, contains('画师'));
    },
  );

  testWidgets(
    'preview dialog keeps workbench data and lets the author confirm duplicate character merges',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final dir = Directory.systemTemp.createTempSync('n0vel_preview_merge_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final first = File('${dir.path}/人物志第一卷.md')
        ..writeAsStringSync('''
表外说明：第一卷人物志使用阶段档案。

### 林小满

第一卷记录。

- 定位：学徒
- 备注：第一卷备注

### 周烬

第一卷记录：铁匠。

- 定位：铁匠
- 备注：第一卷周烬
''');
      final second = File('${dir.path}/人物志第二卷.md')
        ..writeAsStringSync('''
### 林小满

第二卷记录。

- 定位：画师
- 备注：第二卷备注

### 周烬

第二卷记录：师父。

- 定位：师父
- 备注：第二卷周烬
''');
      const workbenchScene = ImportedSceneWorkbenchData(
        sceneTitle: '第一章',
        chapterLabel: '第 1 章',
        manuscriptPath: '正文/第一章.md',
        subScenes: [],
        dialogueOverrides: [],
      );
      final plan = await prepareExternalImportFromFiles(
        [first, second],
        workbenchScenes: const [workbenchScene],
      );
      ExternalImportPlan? selected;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                key: const ValueKey<String>('open-import-preview'),
                onPressed: () async {
                  selected = await showExternalImportPreviewDialog(
                    context,
                    initialPlan: plan,
                  );
                },
                child: const Text('打开预览'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('open-import-preview')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('补充资料 1 条'), findsOneWidget);
      expect(find.text('发现同名人物档案'), findsOneWidget);
      expect(find.text('共 2 组'), findsOneWidget);
      expect(
        find.textContaining('人物志第一卷.md · 身份：学徒 · 经历：第一卷记录。 · 备注：第一卷备注'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(
                const ValueKey<String>('external-import-final-character-count'),
              ),
            )
            .data,
        '最终人物卡：4 张（未选择归并同名档案）',
      );
      final mergeCheckbox = find.byKey(
        const ValueKey<String>('external-import-merge-character-林小满'),
      );
      expect(mergeCheckbox, findsOneWidget);
      await tester.tap(mergeCheckbox);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
              find.byKey(
                const ValueKey<String>('external-import-final-character-count'),
              ),
            )
            .data,
        '最终人物卡：3 张（归并前 4 张，已选择归并 1 份重复档案）',
      );
      await tester.tap(
        find.byKey(
          const ValueKey<String>('external-import-merge-all-characters'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
              find.byKey(
                const ValueKey<String>('external-import-final-character-count'),
              ),
            )
            .data,
        '最终人物卡：2 张（归并前 4 张，已选择归并 2 份重复档案）',
      );
      await tester.tap(
        find.byKey(
          const ValueKey<String>('external-import-clear-merge-characters'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
              find.byKey(
                const ValueKey<String>('external-import-final-character-count'),
              ),
            )
            .data,
        '最终人物卡：4 张（未选择归并同名档案）',
      );
      await tester.tap(mergeCheckbox);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('external-import-confirm-button')),
      );
      await tester.pumpAndSettle();
      expect(selected, isNotNull);
      expect(selected!.mergeDuplicateCharacters, {'林小满'});
      expect(selected!.workbenchScenes, hasLength(1));
      expect(selected!.workbenchScenes.single.sceneTitle, '第一章');
    },
  );

  test(
    'imports character cards from markdown tables and ignores section headings',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_char_table_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/人物志.md');
      file.writeAsStringSync('''
# 人物志

## 两对师徒，一对父女

| 姓名 | 身份 | 性格 | 戏份/伏笔/最终归宿 |
| --- | --- | --- | --- |
| 周烬 | 师父 | 沉静克制 | 最终交出刻刀 |
| 林小满 | 徒弟 | 执拗敏锐 | 在西站等到白鸦 |
| 陈铁 | 铁匠 | 嘴硬心软 | 守着旧铺到结局 |

## 核心人物与身份

| 姓名 | 身份 | 性格 | 戏份/伏笔/最终归宿 |
| --- | --- | --- | --- |
| 白鸦 | 流浪者 | 寡言 | 听见车站的回声 |
''');
      final plan = await prepareExternalImportFromFiles([file]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      final result = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(result.characterCount, 4);
      final names = workspace.characters.map((c) => c.name).toList();
      expect(names, containsAll(['周烬', '林小满', '陈铁', '白鸦']));
      expect(names, isNot(contains('两对师徒，一对父女')));
      expect(names, isNot(contains('核心人物与身份')));
      final zhou = workspace.characters.firstWhere((c) => c.name == '周烬');
      expect(zhou.role, '师父');
      expect(zhou.summary, contains('沉静克制'));
      expect(zhou.summary, contains('最终交出刻刀'));
      expect(zhou.summary, contains('两对师徒，一对父女'));
      expect(zhou.summary, contains('戏份/伏笔/最终归宿'));
    },
  );

  test(
    'imports aliases, numbered names and foreign names from unmarked Markdown files',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_unmarked_names_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/人物设定.md');
      file.writeAsStringSync('''
### 林小满

画师。

- 定位：画师
- 需求：画完地图
- 备注：林小满备注

### 宋慈（笑面虎）

账房。

- 定位：账房
- 需求：查清旧账
- 备注：笑面虎备注

### 老张头（张怀远）

守门人。

- 定位：守门人
- 需求：守住夜门
- 备注：守门备注

### A07

实验体。

- 定位：实验体
- 需求：找到编号来源
- 备注：实验体备注

### Elizabeth

信使。

- 定位：信使
- 需求：送达密信
- 备注：信使备注
''');
      final plan = await prepareExternalImportFromFiles([file]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(
        workspace.characters.map((character) => character.name).toList(),
        unorderedEquals(['林小满', '宋慈（笑面虎）', '老张头（张怀远）', 'A07', 'Elizabeth']),
      );
      final elizabeth = workspace.characters.singleWhere(
        (character) => character.name == 'Elizabeth',
      );
      expect(elizabeth.role, '信使');
      expect(elizabeth.note, '信使备注');
      expect(
        workspace.worldNodes.where((node) => node.type == '补充资料'),
        isEmpty,
      );
    },
  );

  test(
    'links detailed outline chapters to scenes and keeps original chapter numbers',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_outline_link_');
      addTearDown(() => dir.deleteSync(recursive: true));
      for (var number = 15; number <= 17; number++) {
        final chinese = switch (number) {
          15 => '十五',
          16 => '十六',
          _ => '十七',
        };
        File(
          '${dir.path}/第$number章_测试.md',
        ).writeAsStringSync('# 第$chinese章 标题$number\n\n第$number章正文。\n');
      }
      File('${dir.path}/细纲.md').writeAsStringSync('''
# 细纲

## 第十五章 标题15

宋慈把两个时限写在纸上。

## 第十六章 标题16

小满画了三个圈。

## 第十七章 标题17

宋慈决定不走正门。
''');
      File('${dir.path}/故事线.md').writeAsStringSync('''
# 全书总纲

主角团在雾港追查旧账。
''');
      final plan = await prepareExternalImportFromPaths([dir.path]);
      expect(plan.chapterCount, 3);
      expect(
        plan.items
            .where((item) => item.role == ImportedDocumentRole.outline)
            .map((item) => item.sourceName),
        ['故事线.md'],
      );
      expect(
        plan.items
            .where((item) => item.role == ImportedDocumentRole.detailedOutline)
            .map((item) => item.sourceName),
        ['细纲.md'],
      );
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      final result = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(result.chapterCount, 3);
      expect(workspace.scenes.map((s) => s.chapterLabel).toList(), [
        '第 15 章',
        '第 16 章',
        '第 17 章',
      ]);
      expect(workspace.scenes.map((s) => s.summary).toList(), [
        '宋慈把两个时限写在纸上。',
        '小满画了三个圈。',
        '宋慈决定不走正门。',
      ]);
      expect(workspace.currentProject.summary, contains('主角团在雾港追查旧账'));
    },
  );

  test('preserves plan order across multiple setting files', () async {
    final dir = Directory.systemTemp.createTempSync('n0vel_order_');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final index in [1, 2, 3, 4]) {
      File('${dir.path}/细纲$index.md').writeAsStringSync('''
# 细纲

### 第$index卷

第$index卷内容。
''');
    }
    final plan = await prepareExternalImportFromPaths([dir.path]);
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    final draft = registry.resolve<AppDraftStore>();
    await applyExternalImportPlan(
      plan: plan,
      workspaceStore: workspace,
      draftStore: draft,
    );
    expect(workspace.worldNodes.map((n) => n.title).toList(), [
      '第1卷',
      '第2卷',
      '第3卷',
      '第4卷',
    ]);
  });

  test(
    'round-trips quick mark annotations through Markdown zip export',
    () async {
      final exportDir = Directory.systemTemp.createTempSync('n0vel_mark_rt_');
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final sourceRegistry = createTestRegistry();
      addTearDown(sourceRegistry.disposeAll);
      final sourceWorkspace = sourceRegistry.resolve<AppWorkspaceStore>();
      final sourceDraft = sourceRegistry.resolve<AppDraftStore>();
      final sourceMarks = sourceRegistry.resolve<QuickMarkStore>();
      sourceWorkspace.createProject(projectName: '批注测试');
      sourceWorkspace.createScene('第一章 雨夜', chapterLabel: '第 1 章');
      const body = '雨滴敲着窗台。';
      sourceDraft.updateText(body);
      await sourceDraft.flushPersistence();
      await sourceMarks.addAnnotation(
        category: QuickMarkCategory.typo,
        documentText: body,
        startOffset: 2,
        endOffset: 4,
        note: '核对“敲着”',
      );
      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: sourceWorkspace,
        draftStore: sourceDraft,
        outputDirectory: exportDir,
        quickMarkStore: sourceMarks,
      );
      final plan = await prepareExternalImportFromPaths([exported.zipPath]);
      expect(plan.annotationScenes, hasLength(1));
      expect(plan.annotationScenes.single.annotations.single.quotedText, '敲着');

      final targetRegistry = createTestRegistry();
      addTearDown(targetRegistry.disposeAll);
      final targetWorkspace = targetRegistry.resolve<AppWorkspaceStore>();
      final targetDraft = targetRegistry.resolve<AppDraftStore>();
      final targetMarks = targetRegistry.resolve<QuickMarkStore>();
      final imported = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: targetWorkspace,
        draftStore: targetDraft,
        quickMarkStore: targetMarks,
      );
      expect(imported.annotationCount, 1);
      final importedAnnotations = targetMarks.annotationsForScene(
        '${imported.project.id}::${targetWorkspace.currentSceneOrNull!.id}',
      );
      expect(importedAnnotations, hasLength(1));
      expect(importedAnnotations.single.category, QuickMarkCategory.typo);
      expect(importedAnnotations.single.note, '核对“敲着”');
      expect(importedAnnotations.single.anchor.quotedText, '敲着');
    },
  );

  test(
    'round-trips sub-scenes, review entries and dialogue classifications through Markdown zip export',
    () async {
      const body = '“林小”写在门牌上。\n\n他说：“走吧。”';
      const subSceneQuote = '“林小”写在门牌上。';
      final sourceRegistry = createTestRegistry();
      addTearDown(sourceRegistry.disposeAll);
      final sourceWorkspace = sourceRegistry.resolve<AppWorkspaceStore>();
      final sourceDraft = sourceRegistry.resolve<AppDraftStore>();
      final sourceMarks = sourceRegistry.resolve<QuickMarkStore>();
      final sourceSubScenes = sourceRegistry.resolve<SubSceneStore>();
      final sourceDialogue = sourceRegistry.resolve<DialogueSpeakerStore>();
      sourceWorkspace.createProject(projectName: '迁移测试');
      sourceWorkspace.createScene('第一章 门牌', chapterLabel: '第 1 章');
      sourceDraft.updateText(body);
      await sourceDraft.flushPersistence();
      final subScene = await sourceSubScenes.addSubScene(
        title: 'TestScene',
        documentText: body,
        startOffset: 0,
        endOffset: subSceneQuote.length,
      );
      await sourceSubScenes.addReviewEntry(
        subSceneId: subScene.id,
        category: SubSceneReviewCategory.sentenceChinese,
        reviewer: '审阅者',
        content: 'review201',
      );
      await sourceDialogue.setClassification(
        classification: DialogueClassification.written,
        documentText: body,
        startOffset: 0,
        endOffset: 4,
      );
      await sourceMarks.addAnnotation(
        category: QuickMarkCategory.unnaturalExpression,
        documentText: body,
        startOffset: body.indexOf('写在'),
        endOffset: body.indexOf('写在') + 2,
        note: '表达不自然',
      );

      final exportDir = Directory.systemTemp.createTempSync('n0vel_migrate_');
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final sourceScope =
          '${sourceWorkspace.currentProjectId}::${sourceWorkspace.currentSceneOrNull!.id}';
      expect(
        sourceSubScenes.reviewsForScope(sourceScope).single.category.name,
        'sentenceChinese',
      );
      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: sourceWorkspace,
        draftStore: sourceDraft,
        outputDirectory: exportDir,
        quickMarkStore: sourceMarks,
        subSceneStore: sourceSubScenes,
        dialogueSpeakerStore: sourceDialogue,
      );
      final plan = await prepareExternalImportFromPaths([
        exported.zipPath,
      ], suggestedTitle: '改名后的书');
      expect(plan.annotationScenes, hasLength(1));
      expect(plan.workbenchScenes, hasLength(1));
      final exportedScene = plan.workbenchScenes.single;
      expect(exportedScene.subScenes, hasLength(1));
      expect(exportedScene.subScenes.single.title, 'TestScene');
      expect(
        exportedScene.subScenes.single.reviews.single.content,
        'review201',
      );
      expect(
        exportedScene.dialogueOverrides.single.classification,
        DialogueClassification.written.name,
      );

      final targetRegistry = createTestRegistry();
      addTearDown(targetRegistry.disposeAll);
      final targetWorkspace = targetRegistry.resolve<AppWorkspaceStore>();
      final targetDraft = targetRegistry.resolve<AppDraftStore>();
      final targetMarks = targetRegistry.resolve<QuickMarkStore>();
      final targetSubScenes = targetRegistry.resolve<SubSceneStore>();
      final targetDialogue = targetRegistry.resolve<DialogueSpeakerStore>();
      final imported = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: targetWorkspace,
        draftStore: targetDraft,
        quickMarkStore: targetMarks,
        subSceneStore: targetSubScenes,
        dialogueSpeakerStore: targetDialogue,
      );
      expect(imported.project.title, '改名后的书');
      expect(imported.annotationCount, 1);
      expect(imported.subSceneCount, 1);
      expect(imported.reviewEntryCount, 1);
      expect(imported.dialogueOverrideCount, 1);
      final scopeId =
          '${imported.project.id}::${targetWorkspace.currentSceneOrNull!.id}';
      final restoredSubScenes = targetSubScenes.subScenesForScope(scopeId);
      expect(restoredSubScenes, hasLength(1));
      expect(restoredSubScenes.single.title, 'TestScene');
      expect(restoredSubScenes.single.anchor.quotedText, subSceneQuote);
      final restoredReviews = targetSubScenes.reviewsForScope(scopeId);
      expect(restoredReviews, hasLength(1));
      expect(restoredReviews.single.subSceneId, restoredSubScenes.single.id);
      expect(
        restoredReviews.single.category,
        SubSceneReviewCategory.sentenceChinese,
      );
      expect(restoredReviews.single.content, 'review201');
      final restoredOverrides = targetDialogue.overridesForScope(scopeId);
      expect(restoredOverrides, hasLength(1));
      expect(
        restoredOverrides.single.classification,
        DialogueClassification.written,
      );
      expect(restoredOverrides.single.anchor.quotedText, '“林小”');
      expect(targetMarks.annotationsForScene(scopeId), hasLength(1));

      final exportDir2 = Directory.systemTemp.createTempSync('n0vel_migrate2_');
      addTearDown(() => exportDir2.deleteSync(recursive: true));
      final exportedAgain = await exportProjectAsMarkdownZip(
        workspaceStore: targetWorkspace,
        draftStore: targetDraft,
        outputDirectory: exportDir2,
        quickMarkStore: targetMarks,
        subSceneStore: targetSubScenes,
        dialogueSpeakerStore: targetDialogue,
      );
      final planAgain = await prepareExternalImportFromPaths([
        exportedAgain.zipPath,
      ]);
      expect(planAgain.annotationScenes, hasLength(1));
      expect(planAgain.workbenchScenes, hasLength(1));
      expect(planAgain.workbenchScenes.single.subScenes, hasLength(1));
      expect(
        planAgain
            .workbenchScenes
            .single
            .subScenes
            .single
            .reviews
            .single
            .content,
        'review201',
      );
      expect(
        planAgain
            .workbenchScenes
            .single
            .dialogueOverrides
            .single
            .classification,
        DialogueClassification.written.name,
      );
    },
  );

  test(
    'preserves nested world heading hierarchy and duplicate leaf headings',
    () async {
      const nestedWorld = '''
# 设定资料

### 铁律

街上有两条规矩。

#### 白天

##### 开门

挂白牌。

#### 夜晚

##### 开门

挂红牌。
''';
      final dir = Directory.systemTemp.createTempSync('n0vel_world_nested_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final source = File('${dir.path}/设定资料.md')
        ..writeAsStringSync(nestedWorld);
      final initialPlan = await prepareExternalImportFromFiles([source]);
      final sourceRegistry = createTestRegistry();
      addTearDown(sourceRegistry.disposeAll);
      final sourceWorkspace = sourceRegistry.resolve<AppWorkspaceStore>();
      final sourceDraft = sourceRegistry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: initialPlan,
        workspaceStore: sourceWorkspace,
        draftStore: sourceDraft,
      );
      final sourceNode = sourceWorkspace.worldNodes.singleWhere(
        (node) => node.title == '铁律',
      );
      expect(sourceNode.summary, contains('#### 白天'));
      expect(sourceNode.summary, contains('##### 开门'));
      expect(sourceNode.summary, contains('挂白牌。'));
      expect(sourceNode.summary, contains('#### 夜晚'));
      expect(sourceNode.summary, contains('挂红牌。'));
      expect(sourceNode.summary, isNot(contains('挂白牌。 挂红牌。')));
      final dayIndex = sourceNode.summary.indexOf('#### 白天');
      final nightIndex = sourceNode.summary.indexOf('#### 夜晚');
      expect(dayIndex, greaterThanOrEqualTo(0));
      expect(nightIndex, greaterThan(dayIndex));
      expect(
        sourceNode.summary.substring(dayIndex, nightIndex),
        contains('挂白牌。'),
      );
      expect(sourceNode.summary.substring(nightIndex), contains('挂红牌。'));

      var currentWorkspace = sourceWorkspace;
      var currentDraft = sourceDraft;
      for (var cycle = 0; cycle < 3; cycle++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_world_nested_export_$cycle',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: currentWorkspace,
          draftStore: currentDraft,
          outputDirectory: exportDir,
        );
        final plan = await prepareExternalImportFromPaths([exported.zipPath]);
        final targetRegistry = createTestRegistry();
        addTearDown(targetRegistry.disposeAll);
        final targetWorkspace = targetRegistry.resolve<AppWorkspaceStore>();
        final targetDraft = targetRegistry.resolve<AppDraftStore>();
        await applyExternalImportPlan(
          plan: plan,
          workspaceStore: targetWorkspace,
          draftStore: targetDraft,
        );
        final node = targetWorkspace.worldNodes.singleWhere(
          (item) => item.title == '铁律',
        );
        expect(node.summary, sourceNode.summary, reason: 'cycle $cycle');
        expect(node.summary, contains('#### 白天'));
        expect(node.summary, contains('#### 夜晚'));
        expect(node.summary, contains('##### 开门'));
        currentWorkspace = targetWorkspace;
        currentDraft = targetDraft;
      }
    },
  );

  test(
    'round-trips character identities, aliases, workbench records and world hierarchy through three export cycles',
    () async {
      const nestedSummary =
          '街上有两条规矩。\n\n#### 白天\n\n##### 开门\n\n挂白牌。\n\n#### 夜晚\n\n##### 开门\n\n挂红牌。';
      const chapterTwoBody = '红牌落下。\n\n“走吧。”她说。';
      final sourceRegistry = createTestRegistry();
      addTearDown(sourceRegistry.disposeAll);
      final sourceWorkspace = sourceRegistry.resolve<AppWorkspaceStore>();
      final sourceDraft = sourceRegistry.resolve<AppDraftStore>();
      final sourceMarks = sourceRegistry.resolve<QuickMarkStore>();
      final sourceSubScenes = sourceRegistry.resolve<SubSceneStore>();
      final sourceDialogue = sourceRegistry.resolve<DialogueSpeakerStore>();
      sourceWorkspace.createProject(
        projectName: '三轮迁移',
        genre: '幻想',
        summary: '用于验证连续导入导出的作品。',
      );
      sourceWorkspace.createScene(
        '第一章 夜里开门',
        chapterLabel: '第 1 章',
        summary: '第一章摘要：白牌挂起。',
      );
      sourceDraft.updateText('白牌挂起。\n\n“走吧。”他说。');
      await sourceDraft.flushPersistence();
      sourceWorkspace.createScene(
        '第二章 归途',
        chapterLabel: '第 2 章',
        summary: '第二章摘要：红牌落下。',
      );
      sourceDraft.updateText(chapterTwoBody);
      await sourceDraft.flushPersistence();

      const characterSpecs = [
        (
          name: '林小满',
          role: '画师',
          need: '画完旧港地图',
          note: '注意保留画稿',
          summary: '从小在码头长大。',
          reference: '引用摘要·林小满',
        ),
        (
          name: '宋慈（笑面虎）',
          role: '账房',
          need: '查清旧账',
          note: '笑面虎这一阶段负责查账',
          summary: '表面温和，做事严谨。',
          reference: '引用摘要·宋慈',
        ),
        (
          name: '老张头（张怀远）',
          role: '守门人',
          need: '守住夜门',
          note: '老张头与张怀远是同一人的不同阶段',
          summary: '白天守门，夜里巡街。',
          reference: '引用摘要·老张头',
        ),
        (
          name: 'A07',
          role: '实验体',
          need: '找到编号来源',
          note: '实验体编号不可丢失',
          summary: '编号 A07 的档案。',
          reference: '引用摘要·A07',
        ),
        (
          name: 'Elizabeth',
          role: '信使',
          need: '送达密信',
          note: 'Elizabeth 的备注',
          summary: '说话直接。\n\n#### 说话习惯\n\n短句。',
          reference: '引用摘要·Elizabeth',
        ),
      ];
      for (final spec in characterSpecs) {
        sourceWorkspace.createCharacter(
          name: spec.name,
          role: spec.role,
          need: spec.need,
          note: spec.note,
          summary: spec.summary,
          referenceSummary: spec.reference,
        );
      }
      sourceWorkspace.createWorldNode(
        title: '铁律',
        type: '设定',
        location: '旧港',
        detail: '白牌与红牌。\n\n挂错牌者受罚。',
        summary: nestedSummary,
        ruleSummary: '白天挂白牌，夜晚挂红牌。',
        referenceSummary: '引用摘要·铁律',
      );
      final subScene = await sourceSubScenes.addSubScene(
        title: '分场甲',
        documentText: chapterTwoBody,
        startOffset: 0,
        endOffset: '红牌落下。'.length,
      );
      await sourceSubScenes.addReviewEntry(
        subSceneId: subScene.id,
        category: SubSceneReviewCategory.sentenceChinese,
        reviewer: '审阅者',
        content: '审阅记录文本',
      );
      await sourceDialogue.setClassification(
        classification: DialogueClassification.written,
        documentText: chapterTwoBody,
        startOffset: chapterTwoBody.indexOf('“'),
        endOffset: chapterTwoBody.indexOf('”') + 1,
      );
      await sourceMarks.addAnnotation(
        category: QuickMarkCategory.unnaturalExpression,
        documentText: chapterTwoBody,
        startOffset: 0,
        endOffset: 4,
        note: '核对红牌',
      );

      final initialExportDir = Directory.systemTemp.createTempSync(
        'n0vel_cycle0_',
      );
      addTearDown(() => initialExportDir.deleteSync(recursive: true));
      var exported = await exportProjectAsMarkdownZip(
        workspaceStore: sourceWorkspace,
        draftStore: sourceDraft,
        outputDirectory: initialExportDir,
        quickMarkStore: sourceMarks,
        subSceneStore: sourceSubScenes,
        dialogueSpeakerStore: sourceDialogue,
      );
      Map<String, Object?>? previousSnapshot;
      for (var cycle = 1; cycle <= 3; cycle++) {
        final plan = await prepareExternalImportFromPaths([exported.zipPath]);
        expect(plan.unreadableFiles, isEmpty);
        final registry = createTestRegistry();
        addTearDown(registry.disposeAll);
        final workspace = registry.resolve<AppWorkspaceStore>();
        final draft = registry.resolve<AppDraftStore>();
        final marks = registry.resolve<QuickMarkStore>();
        final subScenes = registry.resolve<SubSceneStore>();
        final dialogue = registry.resolve<DialogueSpeakerStore>();
        await applyExternalImportPlan(
          plan: plan,
          workspaceStore: workspace,
          draftStore: draft,
          quickMarkStore: marks,
          subSceneStore: subScenes,
          dialogueSpeakerStore: dialogue,
        );
        final snapshot = await _cycleSnapshot(
          workspace: workspace,
          draft: draft,
          marks: marks,
          subScenes: subScenes,
          dialogue: dialogue,
        );
        if (previousSnapshot == null) {
          expect(snapshot['characterCount'], 5);
          final characters =
              snapshot['characters'] as List<Map<String, Object?>>;
          expect(
            characters.map((item) => item['name']).toList(),
            unorderedEquals(characterSpecs.map((item) => item.name).toList()),
          );
          for (final spec in characterSpecs) {
            final character = characters.singleWhere(
              (item) => item['name'] == spec.name,
            );
            expect(character['role'], spec.role);
            expect(character['need'], spec.need);
            expect(character['note'], spec.note);
            expect(character['summary'], spec.summary);
            expect(character['referenceSummary'], spec.reference);
          }
          final worldNodes =
              snapshot['worldNodes'] as List<Map<String, Object?>>;
          expect(worldNodes, hasLength(1));
          expect(worldNodes.single['title'], '铁律');
          expect(worldNodes.single['summary'], nestedSummary);
          expect(worldNodes.single['detail'], '白牌与红牌。\n\n挂错牌者受罚。');
          expect(worldNodes.single['ruleSummary'], '白天挂白牌，夜晚挂红牌。');
          expect(worldNodes.single['referenceSummary'], '引用摘要·铁律');
          final scenes = snapshot['scenes'] as List<Map<String, Object?>>;
          expect(scenes.map((item) => item['title']).toList(), [
            '第一章 夜里开门',
            '第二章 归途',
          ]);
          expect(scenes.map((item) => item['body']).toList(), [
            '白牌挂起。\n\n“走吧。”他说。',
            chapterTwoBody,
          ]);
          expect(scenes.map((item) => item['summary']).toList(), [
            '第一章摘要：白牌挂起。',
            '第二章摘要：红牌落下。',
          ]);
          expect(snapshot['subSceneTitles'], ['分场甲']);
          expect(snapshot['reviewContents'], ['sentenceChinese|审阅者|审阅记录文本']);
          expect(snapshot['dialogueClasses'], ['written||“走吧。”']);
          expect(snapshot['annotationNotes'], [
            'unnaturalExpression|open|核对红牌|红牌落下',
          ]);
        } else {
          expect(snapshot, previousSnapshot, reason: 'cycle $cycle');
        }
        previousSnapshot = snapshot;
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_cycle_export_${cycle}_',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
          quickMarkStore: marks,
          subSceneStore: subScenes,
          dialogueSpeakerStore: dialogue,
        );
      }
    },
  );

  test(
    'round-trips character identities, aliases and foreign names through three export cycles',
    () async {
      final sourceRegistry = createTestRegistry();
      addTearDown(sourceRegistry.disposeAll);
      final sourceWorkspace = sourceRegistry.resolve<AppWorkspaceStore>();
      final sourceDraft = sourceRegistry.resolve<AppDraftStore>();
      sourceWorkspace.createProject(projectName: '人物三轮');
      final specs = [
        (name: '林小满', role: '画师', note: '备注·林小满'),
        (name: '宋慈（笑面虎）', role: '账房', note: '备注·宋慈'),
        (name: '老张头（张怀远）', role: '守门人', note: '备注·老张头'),
        (name: 'A07', role: '实验体', note: '备注·A07'),
        (name: 'Elizabeth', role: '信使', note: '备注·Elizabeth'),
      ];
      for (final spec in specs) {
        sourceWorkspace.createCharacter(
          name: spec.name,
          role: spec.role,
          note: spec.note,
          summary: '${spec.name} 的经历。',
        );
      }
      var workspace = sourceWorkspace;
      var draft = sourceDraft;
      for (var cycle = 1; cycle <= 3; cycle++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_char_cycle_${cycle}_',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
        );
        final plan = await prepareExternalImportFromPaths([exported.zipPath]);
        final registry = createTestRegistry();
        addTearDown(registry.disposeAll);
        final targetWorkspace = registry.resolve<AppWorkspaceStore>();
        final targetDraft = registry.resolve<AppDraftStore>();
        final result = await applyExternalImportPlan(
          plan: plan,
          workspaceStore: targetWorkspace,
          draftStore: targetDraft,
        );
        expect(result.characterCount, specs.length);
        expect(
          targetWorkspace.characters
              .map((character) => character.name)
              .toList(),
          unorderedEquals(specs.map((spec) => spec.name).toList()),
        );
        for (final spec in specs) {
          final character = targetWorkspace.characters.singleWhere(
            (item) => item.name == spec.name,
          );
          expect(character.role, spec.role);
          expect(character.note, spec.note);
          expect(character.summary, '${spec.name} 的经历。');
        }
        final supplements = targetWorkspace.worldNodes.where(
          (node) => node.type == '补充资料',
        );
        expect(supplements, isEmpty, reason: 'cycle $cycle');
        workspace = targetWorkspace;
        draft = targetDraft;
      }
    },
  );

  test(
    'round-trips 232 character cards without loss across three export cycles',
    () async {
      final sourceRegistry = createTestRegistry();
      addTearDown(sourceRegistry.disposeAll);
      final sourceWorkspace = sourceRegistry.resolve<AppWorkspaceStore>();
      final sourceDraft = sourceRegistry.resolve<AppDraftStore>();
      sourceWorkspace.createProject(projectName: '人物规模');
      final specs = [
        for (var i = 1; i <= 232; i++)
          switch (i % 4) {
            0 => (name: '人物$i（代号$i）', role: '身份$i', note: '备注$i'),
            1 => (name: 'Agent $i', role: '身份$i', note: '备注$i'),
            2 => (
              name: 'A${i.toString().padLeft(3, '0')}',
              role: '身份$i',
              note: '备注$i',
            ),
            _ => (name: '第$i号行动组特别成员', role: '身份$i', note: '备注$i'),
          },
      ];
      for (final spec in specs) {
        sourceWorkspace.createCharacter(
          name: spec.name,
          role: spec.role,
          note: spec.note,
          summary: '${spec.name} 的经历。',
        );
      }
      var workspace = sourceWorkspace;
      var draft = sourceDraft;
      for (var cycle = 1; cycle <= 3; cycle++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_char_scale_${cycle}_',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
        );
        final plan = await prepareExternalImportFromPaths([exported.zipPath]);
        final registry = createTestRegistry();
        addTearDown(registry.disposeAll);
        final targetWorkspace = registry.resolve<AppWorkspaceStore>();
        final targetDraft = registry.resolve<AppDraftStore>();
        final result = await applyExternalImportPlan(
          plan: plan,
          workspaceStore: targetWorkspace,
          draftStore: targetDraft,
        );
        expect(result.characterCount, specs.length, reason: 'cycle $cycle');
        expect(
          targetWorkspace.characters.map((character) => character.name).toSet(),
          specs.map((spec) => spec.name).toSet(),
          reason: 'cycle $cycle',
        );
        for (final character in targetWorkspace.characters) {
          final spec = specs.singleWhere((item) => item.name == character.name);
          expect(character.role, spec.role, reason: 'cycle $cycle');
          expect(character.note, spec.note, reason: 'cycle $cycle');
        }
        expect(
          targetWorkspace.worldNodes.where((node) => node.type == '补充资料'),
          isEmpty,
          reason: 'cycle $cycle',
        );
        workspace = targetWorkspace;
        draft = targetDraft;
      }
    },
  );

  test(
    'preserves world tables inside headings and keeps node counts stable through three export cycles',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_world_table_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final h3File = File('${dir.path}/制卡设定.md')
        ..writeAsStringSync('''
## 制卡等级

制卡分两级。

| 星级 | 称谓 | 规矩 |
| --- | --- | --- |
| 1星 | 绿袍学徒 | 只能用铜刀。 |
| 2星 | 蓝袍师傅 | 可以用银刀。 |

### 制卡工具

制卡工具说明。
''');
      final h2File = File('${dir.path}/登神设定.md')
        ..writeAsStringSync('''
## 制卡等级

制卡分两级。

| 星级 | 称谓 | 规矩 |
| --- | --- | --- |
| 1星 | 绿袍学徒 | 只能用铜刀。 |
| 2星 | 蓝袍师傅 | 可以用银刀。 |

## 制卡工具

制卡工具说明。
''');
      final plan = await prepareExternalImportFromFiles([h3File, h2File]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      var workspace = registry.resolve<AppWorkspaceStore>();
      var draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      void expectTablesPresent(AppWorkspaceStore target, String phase) {
        final text = target.worldNodes
            .map(
              (node) => [
                node.title,
                node.summary,
                node.detail,
                node.ruleSummary,
                node.referenceSummary,
              ].join('\n'),
            )
            .join('\n');
        for (final marker in [
          '制卡分两级。',
          '| 星级 | 称谓 | 规矩 |',
          '| 1星 | 绿袍学徒 | 只能用铜刀。 |',
          '| 2星 | 蓝袍师傅 | 可以用银刀。 |',
        ]) {
          expect(text, contains(marker), reason: '$phase 缺少 $marker');
        }
      }

      expectTablesPresent(workspace, '初始导入');
      final expectedCount = workspace.worldNodes.length;
      for (var cycle = 1; cycle <= 3; cycle++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_world_table_cycle_${cycle}_',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
        );
        final reimportPlan = await prepareExternalImportFromPaths([
          exported.zipPath,
        ]);
        final nextRegistry = createTestRegistry();
        addTearDown(nextRegistry.disposeAll);
        workspace = nextRegistry.resolve<AppWorkspaceStore>();
        draft = nextRegistry.resolve<AppDraftStore>();
        await applyExternalImportPlan(
          plan: reimportPlan,
          workspaceStore: workspace,
          draftStore: draft,
        );
        expect(
          workspace.worldNodes.length,
          expectedCount,
          reason: 'cycle $cycle',
        );
        expectTablesPresent(workspace, '第 $cycle 轮');
      }
    },
  );

  test(
    'keeps world table columns containing name or node words across three export cycles',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_world_columns_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/怪物设定.md')
        ..writeAsStringSync('''
# 怪物设定

| 编号与名称 | 规则 | 破局关键节点 | 奖励 |
| --- | --- | --- | --- |
| 守门铜像 | 不许出声。 | 递上木牌。 | 两把铜钥匙。 |
''');
      final plan = await prepareExternalImportFromFiles([file]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      var workspace = registry.resolve<AppWorkspaceStore>();
      var draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      void expectRow(AppWorkspaceStore target, String phase) {
        expect(target.worldNodes, hasLength(1), reason: phase);
        final node = target.worldNodes.single;
        expect(node.title, '守门铜像', reason: phase);
        expect(node.ruleSummary, '不许出声。', reason: phase);
        expect(node.summary, contains('破局关键节点：递上木牌。'), reason: phase);
        expect(node.summary, contains('奖励：两把铜钥匙。'), reason: phase);
      }

      expectRow(workspace, '初始导入');
      for (var cycle = 1; cycle <= 3; cycle++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_world_columns_cycle_${cycle}_',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
        );
        final reimportPlan = await prepareExternalImportFromPaths([
          exported.zipPath,
        ]);
        final nextRegistry = createTestRegistry();
        addTearDown(nextRegistry.disposeAll);
        workspace = nextRegistry.resolve<AppWorkspaceStore>();
        draft = nextRegistry.resolve<AppDraftStore>();
        await applyExternalImportPlan(
          plan: reimportPlan,
          workspaceStore: workspace,
          draftStore: draft,
        );
        expectRow(workspace, '第 $cycle 轮');
      }
    },
  );

  test(
    'keeps world orphan section headings inside their parent entry across three export cycles',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_world_orphan_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/设定资料.md')
        ..writeAsStringSync('''
# 设定资料

## 制卡等级

制卡分两级。

| 名称 | 规则 |
| --- | --- |
| 绿袍学徒 | 只能用铜刀。 |
| 蓝袍师傅 | 可以用银刀。 |

## 制卡工具

制卡工具由工坊发放。
''');
      final plan = await prepareExternalImportFromFiles([file]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      var workspace = registry.resolve<AppWorkspaceStore>();
      var draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      void expectStructure(AppWorkspaceStore target, String phase) {
        final nodes = target.worldNodes.toList();
        expect(nodes, hasLength(4), reason: phase);
        expect(nodes.map((node) => node.title).toSet(), {
          '设定资料',
          '绿袍学徒',
          '蓝袍师傅',
          '制卡工具',
        }, reason: phase);
        final fallback = nodes.singleWhere((node) => node.title == '设定资料');
        expect(fallback.summary, contains('制卡等级'), reason: phase);
        expect(fallback.summary, contains('制卡分两级。'), reason: phase);
      }

      expectStructure(workspace, '初始导入');
      for (var cycle = 1; cycle <= 3; cycle++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_world_orphan_cycle_${cycle}_',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
        );
        final reimportPlan = await prepareExternalImportFromPaths([
          exported.zipPath,
        ]);
        final nextRegistry = createTestRegistry();
        addTearDown(nextRegistry.disposeAll);
        workspace = nextRegistry.resolve<AppWorkspaceStore>();
        draft = nextRegistry.resolve<AppDraftStore>();
        await applyExternalImportPlan(
          plan: reimportPlan,
          workspaceStore: workspace,
          draftStore: draft,
        );
        expectStructure(workspace, '第 $cycle 轮');
      }
    },
  );

  test(
    'does not turn group headings into character cards while keeping long and special names',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_char_groups_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final tableFile = File('${dir.path}/人物志.md')
        ..writeAsStringSync('''
# 人物志

## 第一部　黑街蛰伏

| 姓名 | 身份 | 性格 |
| --- | --- | --- |
| 周烬 | 师父 | 沉静克制 |
| 林小满 | 徒弟 | 执拗敏锐 |

## 有些话只肯跟另一个人讲

| 姓名 | 身份 | 性格 |
| --- | --- | --- |
| 白鸦 | 流浪者 | 寡言 |

## 第二部　天枢内环

| 姓名 | 身份 | 性格 |
| --- | --- | --- |
| 陈铁 | 铁匠 | 嘴硬心软 |
''');
      final headingFile = File('${dir.path}/人物志分部.md')
        ..writeAsStringSync('''
# 人物志

## 第一部　黑街蛰伏

### 司徒长夜（黑街笑面虎）

第一阶段。

### Agent 07

第二阶段。

## 第二部　天枢内环

### 第三个人

第三阶段。
''');
      final plan = await prepareExternalImportFromFiles([
        tableFile,
        headingFile,
      ]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      final result = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(result.characterCount, 7);
      expect(result.worldNodeCount, 0);
      final names = workspace.characters.map((c) => c.name).toList();
      expect(
        names,
        unorderedEquals([
          '周烬',
          '林小满',
          '白鸦',
          '陈铁',
          '司徒长夜（黑街笑面虎）',
          'Agent 07',
          '第三个人',
        ]),
      );
      for (final heading in ['第一部　黑街蛰伏', '第二部　天枢内环', '有些话只肯跟另一个人讲']) {
        expect(names, isNot(contains(heading)));
      }
      final zhou = workspace.characters.firstWhere((c) => c.name == '周烬');
      expect(zhou.summary, contains('第一部　黑街蛰伏'));
      final bai = workspace.characters.firstWhere((c) => c.name == '白鸦');
      expect(bai.summary, contains('有些话只肯跟另一个人讲'));
    },
  );

  test(
    'preserves non-roster tables inside character cards through three export cycles',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_char_table_body_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/人物设定.md')
        ..writeAsStringSync('''
### 林澄

性格沉稳。

| 阶段 | 能力 |
| --- | --- |
| 第一年 | 观察 |
| 第三年 | 决断 |
''');
      final plan = await prepareExternalImportFromFiles([file]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      var workspace = registry.resolve<AppWorkspaceStore>();
      var draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      void expectTable(AppWorkspaceStore target, String phase) {
        final character = target.characters.single;
        expect(character.name, '林澄', reason: phase);
        expect(character.summary, contains('| 阶段 | 能力 |'), reason: phase);
        expect(character.summary, contains('| 第一年 | 观察 |'), reason: phase);
        expect(character.summary, contains('| 第三年 | 决断 |'), reason: phase);
      }

      expectTable(workspace, '初始导入');
      for (var cycle = 1; cycle <= 3; cycle++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_char_table_body_cycle_${cycle}_',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
        );
        final reimportPlan = await prepareExternalImportFromPaths([
          exported.zipPath,
        ]);
        final nextRegistry = createTestRegistry();
        addTearDown(nextRegistry.disposeAll);
        workspace = nextRegistry.resolve<AppWorkspaceStore>();
        draft = nextRegistry.resolve<AppDraftStore>();
        await applyExternalImportPlan(
          plan: reimportPlan,
          workspaceStore: workspace,
          draftStore: draft,
        );
        expectTable(workspace, '第 $cycle 轮');
      }
    },
  );

  test(
    'reports progress while preparing and applying an import and exporting',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_progress_');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/人物设定.md').writeAsStringSync('### 林澄\n\n冷静。\n');
      File('${dir.path}/设定资料.md').writeAsStringSync('### 旧港\n\n雾气终年不散。\n');
      File('${dir.path}/第一章 起雾.md').writeAsStringSync('# 第一章 起雾\n\n码头钟声。\n');

      final previewEvents = <ImportExportProgress>[];
      final plan = await prepareExternalImportFromPaths([
        dir.path,
      ], onProgress: previewEvents.add);
      expect(previewEvents.first.message, '正在读取文件或解压压缩包…');
      expect(
        previewEvents.map((event) => event.message),
        containsAllInOrder([
          '正在读取批注与工作台记录…',
          '正在识别导入文件（共 3 个）…',
          '正在识别导入文件（1/3 个）…',
          '正在识别导入文件（2/3 个）…',
          '正在识别导入文件（3/3 个）…',
        ]),
      );
      expect(previewEvents.first.fraction, isNull);
      expect(previewEvents.last.fraction, 1.0);

      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      final applyEvents = <ImportExportProgress>[];
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
        onProgress: applyEvents.add,
      );
      expect(applyEvents.first.message, '正在整理导入资料…');
      expect(
        applyEvents.map((event) => event.message),
        containsAllInOrder([
          '正在导入正文（共 1 章）…',
          '正在导入正文（1/1 章）…',
          '正在导入人物设定（共 1 张人物卡）…',
          '正在导入人物设定（1/1 张人物卡）…',
          '正在导入细纲与设定资料（共 1 条）…',
          '正在导入细纲与设定资料（1/1 条）…',
          '正在保存导入结果…',
        ]),
      );
      final applyFractions = [
        for (final event in applyEvents)
          if (event.fraction != null) event.fraction!,
      ];
      expect(applyFractions.first, 0);
      for (var i = 1; i < applyFractions.length; i++) {
        expect(applyFractions[i], greaterThanOrEqualTo(applyFractions[i - 1]));
      }
      expect(applyFractions.last, lessThan(1.0));

      final zipEvents = <ImportExportProgress>[];
      await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: dir,
        onProgress: zipEvents.add,
      );
      expect(zipEvents.first.message, '正在整理导出资料…');
      expect(
        zipEvents.map((event) => event.message),
        containsAllInOrder([
          '正在整理导出资料…',
          '正在导出人物设定（共 1 位）…',
          '正在导出设定资料（共 1 条）…',
          '正在读取并写入正文（共 1 章）…',
          '正在生成压缩包…',
        ]),
      );
      final zipFractions = [for (final event in zipEvents) event.fraction!];
      for (var i = 1; i < zipFractions.length; i++) {
        expect(zipFractions[i], greaterThanOrEqualTo(zipFractions[i - 1]));
      }

      final singleEvents = <ImportExportProgress>[];
      await exportProjectAsSingleFile(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: dir,
        format: StandardExportFormat.markdown,
        mode: StandardExportMode.manuscript,
        onProgress: singleEvents.add,
      );
      expect(
        singleEvents.map((event) => event.message),
        containsAllInOrder(['正在读取正文（共 1 章）…', '正在读取正文（1/1 章）…', '正在生成导出文件…']),
      );
      final singleFractions = [
        for (final event in singleEvents) event.fraction!,
      ];
      expect(singleFractions.first, 0);
      expect(singleFractions.last, lessThan(1.0));
    },
  );

  test(
    'throttles preview progress for large file batches and still reads every file',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_many_files_');
      addTearDown(() => dir.deleteSync(recursive: true));
      for (var i = 1; i <= 60; i++) {
        File('${dir.path}/设定$i.md').writeAsStringSync('### 第$i卷\n\n第$i卷内容。\n');
      }
      final events = <ImportExportProgress>[];
      final plan = await prepareExternalImportFromPaths([
        dir.path,
      ], onProgress: events.add);
      expect(plan.items, hasLength(60));
      final fileEvents = events
          .where((event) => event.message.startsWith('正在识别导入文件'))
          .toList();
      expect(fileEvents.length, lessThanOrEqualTo(51));
      expect(fileEvents.first.message, '正在识别导入文件（共 60 个）…');
      expect(fileEvents.last.message, '正在识别导入文件（60/60 个）…');
      expect(fileEvents.last.fraction, 1.0);
    },
  );

  testWidgets(
    'shows live progress during export and import and clears it afterwards',
    (tester) async {
      registerAppRoutes();
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_ui_progress_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      debugExportDirectoryPickerOverride = () async => exportDir.path;

      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '进度笔记', summary: '验证进度展示。');
      for (var i = 1; i <= 3; i++) {
        workspace.createScene('第$i章', chapterLabel: '第 $i 章');
        draft.updateText('第$i章正文。');
        await draft.flushPersistence();
      }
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

      Future<void> pumpUntilProgressVisible() async {
        for (var i = 0; i < 20; i++) {
          if (find
              .byKey(ProjectImportExportPage.progressBarKey)
              .evaluate()
              .isNotEmpty) {
            return;
          }
          await tester.pump(const Duration(milliseconds: 10));
        }
        expect(
          find.byKey(ProjectImportExportPage.progressBarKey),
          findsOneWidget,
        );
      }

      await tester.tap(find.byKey(ProjectImportExportPage.exportZipButtonKey));
      await pumpUntilProgressVisible();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(ProjectImportExportPage.progressBarKey),
            )
            .value,
        isNotNull,
      );
      expect(
        find.byKey(ProjectImportExportPage.progressPercentKey),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(find.byKey(ProjectImportExportPage.statusMessageKey))
            .data,
        startsWith('正在'),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(ProjectImportExportPage.progressBarKey), findsNothing);
      expect(find.textContaining('已导出《进度笔记》压缩包'), findsOneWidget);

      debugLocalFilePickerOverride = ({required bool pickFolder}) async => [
        '${exportDir.path}/进度笔记-导出.zip',
      ];
      await tester.tap(
        find.byKey(const ValueKey<String>('external-import-pick-files')),
      );
      await pumpUntilProgressVisible();
      expect(
        tester
            .widget<Text>(find.byKey(ProjectImportExportPage.statusMessageKey))
            .data,
        startsWith('正在'),
      );
      await tester.pumpAndSettle();
      expect(find.text('导入预览与分类确认'), findsOneWidget);
      expect(find.byKey(ProjectImportExportPage.progressBarKey), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey<String>('external-import-confirm-button')),
      );
      await pumpUntilProgressVisible();
      expect(
        tester
            .widget<Text>(find.byKey(ProjectImportExportPage.statusMessageKey))
            .data,
        startsWith('正在'),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(ProjectImportExportPage.progressBarKey), findsNothing);
      expect(workspace.projects, hasLength(2));
    },
  );

  test(
    'recognizes padded, punctuated, circled, and Roman-numeral chapter headings',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_public_headings_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/公开章节.txt')
        ..writeAsStringSync('''
 第八三回     心猿識得丹頭　姹女還歸本性
第八三回正文。

第一○○回：漢兵劫寨破曹真，武侯鬥陣辱仲達
第一百回正文。

第一二○回：薦杜預老將獻新謀，降孫皓三分歸一統
第一百二十回正文。

第二回：張翼德怒鞭督郵，何國舅謀誅宦豎
第二回正文。

## 第2章 面试？我是来教你们写代码的
第二章正文。

 Chapter I.]
第一章英文正文。

CHAPTER II.
第二章英文正文。

CHAPTER LXI.
第六十一章英文正文。
''');
      final plan = await prepareExternalImportFromFiles([file]);
      expect(plan.chapterCount, 8);
      final titles = plan.items.single.chapters
          .map((chapter) => chapter.title)
          .toList();
      expect(titles[0], startsWith('第八三回'));
      expect(titles[0], contains('心猿識得丹頭'));
      expect(titles[1], '第一○○回：漢兵劫寨破曹真，武侯鬥陣辱仲達');
      expect(titles[2], '第一二○回：薦杜預老將獻新謀，降孫皓三分歸一統');
      expect(titles[3], '第二回：張翼德怒鞭督郵，何國舅謀誅宦豎');
      expect(titles[4], '第2章 面试？我是来教你们写代码的');
      expect(titles[5], 'Chapter I.]');
      expect(titles[6], 'CHAPTER II.');
      expect(titles[7], 'CHAPTER LXI.');

      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(workspace.scenes.map((scene) => scene.chapterLabel).toList(), [
        '第 83 章',
        '第 100 章',
        '第 120 章',
        '第 2 章',
        '第 2 章',
        '第 1 章',
        '第 2 章',
        '第 61 章',
      ]);
      final firstBody = await draft.readTextForScope(
        '${workspace.currentProjectId}::${workspace.scenes[0].id}',
      );
      expect(firstBody, contains('第八三回正文。'));
      expect(firstBody, isNot(contains('心猿識得丹頭')));
      final chinesePunctuationBody = await draft.readTextForScope(
        '${workspace.currentProjectId}::${workspace.scenes[4].id}',
      );
      expect(chinesePunctuationBody, contains('第二章正文。'));
      expect(chinesePunctuationBody, isNot(contains('面试？')));
    },
  );

  test(
    'classifies folder-based character and world documents and uses frontmatter titles',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_public_folders_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final root = Directory('${dir.path}/content');
      final storyDir = Directory('${root.path}/story/chapters/001-C1')
        ..createSync(recursive: true);
      final characterDir = Directory('${root.path}/world/characters')
        ..createSync(recursive: true);
      final loreDir = Directory('${root.path}/world/lore')
        ..createSync(recursive: true);
      final itemsDir = Directory('${root.path}/world/items')
        ..createSync(recursive: true);
      File('${storyDir.path}/s001-all-hands.md').writeAsStringSync('''
---
scene_id: od-c1-s1
title: "All-Hands"
chapter: C1
characters_present: [hero]
---

## Beat
See Yi Oh announces a 15% cut.
''');
      File('${characterDir.path}/hero.md').writeAsStringSync('''
---
id: hero
name: Hero Name
role: protagonist
---

## Description
A careful engineer.

## Relationships
### Mentor
Knows the ropes.
''');
      File('${loreDir.path}/polsia.md').writeAsStringSync('''
---
name: Polsia
type: faction
---

## Overview
A 200-person AI company.
''');
      File('${itemsDir.path}/the-q3-list.md').writeAsStringSync('''
---
name: The Q3 List
type: document
---

## Description
The ranked list of who gets cut.
''');

      final plan = await prepareExternalImportFromPaths([
        root.path,
      ], suggestedTitle: 'Office Drama');
      expect(plan.chapterCount, 1);
      expect(plan.characterCount, 1);
      expect(plan.worldSettingCount, 2);
      final chapterItem = plan.items.singleWhere(
        (item) => item.role == ImportedDocumentRole.manuscript,
      );
      expect(chapterItem.chapters.single.title, 'All-Hands');

      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      final result = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(result.chapterCount, 1);
      expect(result.characterCount, 1);
      expect(result.worldNodeCount, 2);
      expect(workspace.scenes.single.title, 'All-Hands');
      final body = await draft.readTextForScope(
        '${workspace.currentProjectId}::${workspace.scenes.single.id}',
      );
      expect(body, contains('See Yi Oh announces a 15% cut.'));
      expect(body, isNot(contains('scene_id:')));

      final character = workspace.characters.single;
      expect(character.name, 'Hero Name');
      expect(character.summary, contains('A careful engineer.'));
      expect(character.summary, contains('Mentor'));
      expect(
        workspace.characters.map((item) => item.name),
        isNot(contains('Description')),
      );

      expect(workspace.worldNodes.map((node) => node.title).toSet(), {
        'Polsia',
        'The Q3 List',
      });
      final polsia = workspace.worldNodes.singleWhere(
        (node) => node.title == 'Polsia',
      );
      expect(polsia.summary, contains('A 200-person AI company.'));
      expect(
        workspace.worldNodes.where((node) => node.type == '补充资料'),
        isEmpty,
      );
    },
  );

  test('parses short and positional Chinese chapter numerals', () {
    expect(parseChineseNumeral('八三'), 83);
    expect(parseChineseNumeral('一〇〇'), 100);
    expect(parseChineseNumeral('一二〇'), 120);
    expect(parseChineseNumeral('一百零八'), 108);
    expect(parseChineseNumeral('十'), 10);
    expect(parseChineseNumeral('两千零二十四'), 2024);
  });

  test(
    'keeps exported chapter order across mixed chapter numbering styles',
    () async {
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_mixed_order_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final cases = [
        ['序言', '第一回 灵根', '第二回 大道'],
        ['序言', 'Chapter I.]', 'CHAPTER II.'],
      ];
      for (var caseIndex = 0; caseIndex < cases.length; caseIndex++) {
        final titles = cases[caseIndex];
        final sourceRegistry = createTestRegistry();
        addTearDown(sourceRegistry.disposeAll);
        final sourceWorkspace = sourceRegistry.resolve<AppWorkspaceStore>();
        final sourceDraft = sourceRegistry.resolve<AppDraftStore>();
        sourceWorkspace.createProject(projectName: '混排章序$caseIndex');
        for (var i = 0; i < titles.length; i++) {
          sourceWorkspace.createScene(titles[i], summary: '摘要${i + 1}');
          sourceDraft.updateText('正文${caseIndex}_${i + 1}');
          await sourceDraft.flushPersistence();
        }
        final caseDir = Directory('${exportDir.path}/case$caseIndex')
          ..createSync();
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: sourceWorkspace,
          draftStore: sourceDraft,
          outputDirectory: caseDir,
        );

        final targetRegistry = createTestRegistry();
        addTearDown(targetRegistry.disposeAll);
        final targetWorkspace = targetRegistry.resolve<AppWorkspaceStore>();
        final targetDraft = targetRegistry.resolve<AppDraftStore>();
        await applyExternalImportPlan(
          plan: await prepareExternalImportFromPaths([exported.zipPath]),
          workspaceStore: targetWorkspace,
          draftStore: targetDraft,
        );
        expect(
          targetWorkspace.scenes.map((scene) => scene.title).toList(),
          titles,
        );
        expect(targetWorkspace.scenes.map((scene) => scene.summary).toList(), [
          '摘要1',
          '摘要2',
          '摘要3',
        ]);
        for (var i = 0; i < titles.length; i++) {
          final body = await targetDraft.readTextForScope(
            '${targetWorkspace.currentProjectId}::${targetWorkspace.scenes[i].id}',
          );
          expect(body, contains('正文${caseIndex}_${i + 1}'));
        }
      }
    },
  );

  test(
    'keeps blank-name table rows, note rows and group headings through export cycles',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_rows_groups_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final characterFile = File('${dir.path}/人物志.md')
        ..writeAsStringSync('''
# 人物志

## 主要人物

| 姓名 | 身份 | 性格 | 说明 |
| --- | --- | --- | --- |
|  |  |  | 表格开头说明保留 |
| 周烬 | 师父 | 沉静克制 | 本行是主角 |
|  | 师父 |  | 雨夜会修补旧伞 |
| 说明 |  |  | 本表只记录第一卷人物 |
| 林小满 | 徒弟 | 执拗敏锐 | 主角的徒弟 |
''');
      final worldFile = File('${dir.path}/设定资料.md')
        ..writeAsStringSync('''
# 设定资料

## 旧港分区

| 名称 | 类型 | 规则 | 备注 |
| --- | --- | --- | --- |
|  |  |  | 分区前置说明 |
| 北栈房 | 地点 | 子夜后禁止提灯 | 码头仓库 |
|  |  |  | 地下暗窖另有旧海图 |
| 说明 |  |  | 以上分区只覆盖第一卷 |
''');
      final plan = await prepareExternalImportFromFiles([
        characterFile,
        worldFile,
      ]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      var workspace = registry.resolve<AppWorkspaceStore>();
      var draft = registry.resolve<AppDraftStore>();
      final result = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(result.characterCount, 2);
      expect(
        workspace.characters.map((character) => character.name).toList(),
        unorderedEquals(['周烬', '林小满']),
      );
      expect(workspace.worldNodes, hasLength(2));
      final worldNode = workspace.worldNodes.singleWhere(
        (node) => node.title == '北栈房',
      );
      expect(worldNode.type, '地点');
      expect(worldNode.ruleSummary, '子夜后禁止提灯');
      final unclassified = workspace.worldNodes.singleWhere(
        (node) => node.type == '待归类人物',
      );
      expect(unclassified.title, contains('未命名人物'));
      expect(
        unclassified.summary,
        allOf(contains('分组：主要人物'), contains('身份：师父'), contains('雨夜会修补旧伞')),
      );

      void expectContent(AppWorkspaceStore target, String phase) {
        final characters = {
          for (final character in target.characters) character.name: character,
        };
        expect(characters.keys, unorderedEquals(['周烬', '林小满']), reason: phase);
        final zhou = characters['周烬']!;
        expect(zhou.summary, contains('分组：主要人物'), reason: phase);
        expect(zhou.summary, contains('表格开头说明保留'), reason: phase);
        expect(zhou.summary, isNot(contains('雨夜会修补旧伞')), reason: phase);
        expect(zhou.summary, contains('本表只记录第一卷人物'), reason: phase);
        expect(characters['林小满']!.summary, contains('分组：主要人物'), reason: phase);
        final nodes = target.worldNodes.toList();
        expect(nodes, hasLength(2), reason: phase);
        final node = nodes.singleWhere((item) => item.title == '北栈房');
        expect(node.summary, contains('分组：旧港分区'), reason: phase);
        expect(node.summary, contains('分区前置说明'), reason: phase);
        expect(node.summary, contains('地下暗窖另有旧海图'), reason: phase);
        expect(node.summary, contains('以上分区只覆盖第一卷'), reason: phase);
        final worldText = nodes
            .map((item) => '${item.title}\n${item.summary}')
            .join('\n\n');
        expect(worldText, contains('分组：主要人物'), reason: phase);
        expect(worldText, contains('身份：师父'), reason: phase);
        expect(worldText, contains('雨夜会修补旧伞'), reason: phase);
      }

      expectContent(workspace, '初始导入');
      for (var cycle = 1; cycle <= 3; cycle++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_rows_groups_export_$cycle',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
        );
        final reimportPlan = await prepareExternalImportFromPaths([
          exported.zipPath,
        ]);
        final nextRegistry = createTestRegistry();
        addTearDown(nextRegistry.disposeAll);
        workspace = nextRegistry.resolve<AppWorkspaceStore>();
        draft = nextRegistry.resolve<AppDraftStore>();
        await applyExternalImportPlan(
          plan: reimportPlan,
          workspaceStore: workspace,
          draftStore: draft,
        );
        expectContent(workspace, '第 $cycle 轮');
      }
    },
  );

  test(
    'keeps parent heading groups for heading-based characters and settings through export cycles',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_heading_groups_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final characterFile = File('${dir.path}/人物志.md')
        ..writeAsStringSync('''
# 人物志

## 第一部　黑街蛰伏

### 司徒长夜

第一阶段。

## 第二部　天枢内环

### 第三个人

第三阶段。

### 人物表

| 姓名 | 身份 | 性格 |
| --- | --- | --- |
| 白鸦 | 流浪者 | 寡言 |
''');
      final worldFile = File('${dir.path}/设定资料.md')
        ..writeAsStringSync('''
# 设定资料

## 东方大陆

### 青云宗

宗门规矩。

## 西方大陆

### 白塔

白塔规矩。
''');
      final plan = await prepareExternalImportFromFiles([
        characterFile,
        worldFile,
      ]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      var workspace = registry.resolve<AppWorkspaceStore>();
      var draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );

      void expectGroups(AppWorkspaceStore target, String phase) {
        final characters = {
          for (final character in target.characters) character.name: character,
        };
        expect(
          characters.keys,
          unorderedEquals(['司徒长夜', '第三个人', '白鸦']),
          reason: phase,
        );
        expect(
          characters['司徒长夜']!.summary,
          allOf(contains('分组：第一部　黑街蛰伏'), contains('第一阶段')),
          reason: phase,
        );
        expect(
          characters['司徒长夜']!.summary,
          isNot(contains('天枢内环')),
          reason: phase,
        );
        expect(
          characters['第三个人']!.summary,
          allOf(contains('分组：第二部　天枢内环'), contains('第三阶段')),
          reason: phase,
        );
        expect(
          characters['白鸦']!.summary,
          allOf(contains('分组：第二部　天枢内环'), contains('寡言')),
          reason: phase,
        );
        final nodes = {for (final node in target.worldNodes) node.title: node};
        expect(nodes.keys, unorderedEquals(['青云宗', '白塔']), reason: phase);
        expect(
          nodes['青云宗']!.summary,
          allOf(contains('分组：东方大陆'), contains('宗门规矩')),
          reason: phase,
        );
        expect(
          nodes['白塔']!.summary,
          allOf(contains('分组：西方大陆'), contains('白塔规矩')),
          reason: phase,
        );
      }

      expectGroups(workspace, '初始导入');
      for (var cycle = 1; cycle <= 3; cycle++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_heading_groups_export_$cycle',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
        );
        final reimportPlan = await prepareExternalImportFromPaths([
          exported.zipPath,
        ]);
        final nextRegistry = createTestRegistry();
        addTearDown(nextRegistry.disposeAll);
        workspace = nextRegistry.resolve<AppWorkspaceStore>();
        draft = nextRegistry.resolve<AppDraftStore>();
        await applyExternalImportPlan(
          plan: reimportPlan,
          workspaceStore: workspace,
          draftStore: draft,
        );
        expectGroups(workspace, '第 $cycle 轮');
      }
    },
  );

  test(
    'keeps guide and note documents out of character cards while preserving their content',
    () async {
      final dir = Directory.systemTemp.createTempSync('n0vel_note_docs_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final root = Directory('${dir.path}/content')..createSync();
      final characterDir = Directory('${root.path}/characters')
        ..createSync(recursive: true);
      File('${root.path}/人物说明.md').writeAsStringSync('''
这里说明人物卡的填写方法。
''');
      File('${characterDir.path}/说明.md').writeAsStringSync('''
人物卡填写说明：
每个文件对应一个人物。
''');
      File('${characterDir.path}/README.md').writeAsStringSync('''
# 人物目录说明

按人物名字命名文件。
''');
      File('${characterDir.path}/林昭.md').writeAsStringSync('''
---
name: 林昭
---

冷静的调查员。
''');
      final plan = await prepareExternalImportFromPaths([
        root.path,
      ], suggestedTitle: '说明文件');
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      var workspace = registry.resolve<AppWorkspaceStore>();
      var draft = registry.resolve<AppDraftStore>();
      final result = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(result.characterCount, 1);
      expect(workspace.characters.single.name, '林昭');
      expect(workspace.characters.single.summary, contains('冷静的调查员'));

      void expectContent(AppWorkspaceStore target, String phase) {
        expect(target.characters.map((item) => item.name).toList(), [
          '林昭',
        ], reason: phase);
        final worldText = target.worldNodes
            .map((node) => '${node.title}\n${node.summary}')
            .join('\n\n');
        expect(worldText, contains('这里说明人物卡的填写方法'), reason: phase);
        expect(worldText, contains('人物卡填写说明'), reason: phase);
        expect(worldText, contains('按人物名字命名文件'), reason: phase);
      }

      expectContent(workspace, '初始导入');
      for (var cycle = 1; cycle <= 2; cycle++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_note_docs_export_$cycle',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
        );
        final reimportPlan = await prepareExternalImportFromPaths([
          exported.zipPath,
        ]);
        final nextRegistry = createTestRegistry();
        addTearDown(nextRegistry.disposeAll);
        workspace = nextRegistry.resolve<AppWorkspaceStore>();
        draft = nextRegistry.resolve<AppDraftStore>();
        await applyExternalImportPlan(
          plan: reimportPlan,
          workspaceStore: workspace,
          draftStore: draft,
        );
        expectContent(workspace, '第 $cycle 轮');
      }
    },
  );

  test(
    'keeps unnamed character and setting rows as separate records through export cycles',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_bug01_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '人物表.md', '''
# 人物设定

| 姓名 | 身份 | 备注 |
| --- | --- | --- |
| 赵平 | 船工 | 话少。 |
|  | 药铺掌柜 | 左臂有一道月牙疤。 |
''');
      _writeRelative(root, '门禁表.md', '''
# 设定资料

| 名称 | 规则摘要 | 详情 |
| --- | --- | --- |
| 铜门 | 白天必须开门 | 敲门三下。 |
|  | 夜间必须熄灯。 | 破解方法：摘下蓝灯罩。 |
''');

      final characterDoc = parseCharacterDocument(
        File('${root.path}/人物表.md').readAsStringSync(),
        fallbackName: '人物表',
      );
      expect(characterDoc.entries.map((entry) => entry.name), ['赵平']);
      expect(characterDoc.unclassifiedRows, hasLength(1));
      expect(
        characterDoc.unclassifiedRows.single.summary,
        allOf(contains('药铺掌柜'), contains('左臂有一道月牙疤')),
      );

      final worldDoc = parseWorldDocument(
        File('${root.path}/门禁表.md').readAsStringSync(),
        fallbackTitle: '门禁表',
      );
      expect(worldDoc.entries.map((entry) => entry.title), ['铜门']);
      expect(worldDoc.unclassifiedRows, hasLength(1));
      final unnamedSetting = worldDoc.unclassifiedRows.single;
      expect(unnamedSetting.entry.ruleSummary, contains('夜间必须熄灯。'));
      expect(
        '${unnamedSetting.entry.summary}\n${unnamedSetting.entry.detail}',
        contains('摘下蓝灯罩'),
      );

      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      var workspace = registry.resolve<AppWorkspaceStore>();
      var draft = registry.resolve<AppDraftStore>();
      final result = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(result.characterCount, 1);

      void expectContent(AppWorkspaceStore target, String phase) {
        expect(target.characters.map((item) => item.name).toList(), [
          '赵平',
        ], reason: phase);
        expect(
          '${target.characters.single.role}\n${target.characters.single.need}\n'
          '${target.characters.single.note}\n${target.characters.single.summary}',
          contains('船工'),
          reason: phase,
        );
        expect(
          target.worldNodes.map((node) => node.title),
          isNot(contains('赵平')),
          reason: phase,
        );
        expect(target.worldNodes, hasLength(3), reason: phase);
        final copperGate = target.worldNodes.singleWhere(
          (node) => node.title == '铜门',
        );
        final copperText =
            '${copperGate.summary}\n${copperGate.ruleSummary}\n${copperGate.detail}';
        expect(copperText, contains('白天必须开门'), reason: phase);
        expect(copperText, contains('敲门三下'), reason: phase);
        expect(copperText, isNot(contains('夜间必须熄灯')), reason: phase);
        expect(copperText, isNot(contains('摘下蓝灯罩')), reason: phase);
        final unnamedCharacter = target.worldNodes.singleWhere(
          (node) => node.type == '待归类人物',
        );
        expect(
          unnamedCharacter.summary,
          allOf(contains('药铺掌柜'), contains('左臂有一道月牙疤')),
          reason: phase,
        );
        final unnamedWorld = target.worldNodes.singleWhere(
          (node) => node.type == '待归类设定',
        );
        expect(unnamedWorld.ruleSummary, contains('夜间必须熄灯'), reason: phase);
        expect(
          '${unnamedWorld.summary}\n${unnamedWorld.detail}',
          contains('摘下蓝灯罩'),
          reason: phase,
        );
      }

      expectContent(workspace, '初始导入');
      for (var cycle = 1; cycle <= 2; cycle++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_bug01_export_$cycle',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
        );
        final paths = _centralDirectoryPaths(File(exported.zipPath));
        final settingEntry = '${exported.bookTitle}/设定资料.md';
        expect(paths, contains(settingEntry));
        final settingText = _readZipEntry(exported.zipPath, settingEntry);
        for (final marker in [
          '药铺掌柜',
          '左臂有一道月牙疤',
          '夜间必须熄灯',
          '摘下蓝灯罩',
          '白天必须开门',
          '敲门三下',
        ]) {
          expect(
            RegExp(RegExp.escape(marker)).allMatches(settingText).length,
            1,
            reason: '第 $cycle 轮导出中 $marker 应恰好出现一次',
          );
        }
        final reimportPlan = await prepareExternalImportFromPaths([
          exported.zipPath,
        ]);
        final nextRegistry = createTestRegistry();
        addTearDown(nextRegistry.disposeAll);
        workspace = nextRegistry.resolve<AppWorkspaceStore>();
        draft = nextRegistry.resolve<AppDraftStore>();
        await applyExternalImportPlan(
          plan: reimportPlan,
          workspaceStore: workspace,
          draftStore: draft,
        );
        expectContent(workspace, '第 $cycle 轮回导');
      }
    },
  );

  test(
    'creates one complete card per row once blank names are filled',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_bug01_named_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '人物表.md', '''
# 人物设定

| 姓名 | 身份 | 备注 |
| --- | --- | --- |
| 赵平 | 船工 | 话少。 |
| 钱伯 | 药铺掌柜 | 左臂有一道月牙疤。 |
''');
      _writeRelative(root, '门禁表.md', '''
# 设定资料

| 名称 | 规则摘要 | 详情 |
| --- | --- | --- |
| 铜门 | 白天必须开门 | 敲门三下。 |
| 铁门 | 夜间必须熄灯。 | 破解方法：摘下蓝灯罩。 |
''');
      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      final result = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(result.characterCount, 2);
      final characters = {
        for (final item in workspace.characters) item.name: item,
      };
      expect(characters.keys, unorderedEquals(['赵平', '钱伯']));
      String characterText(String name) {
        final item = characters[name]!;
        return '${item.role}\n${item.need}\n${item.note}\n${item.summary}';
      }

      expect(characterText('赵平'), contains('船工'));
      expect(characterText('赵平'), isNot(contains('月牙疤')));
      expect(characterText('钱伯'), allOf(contains('药铺掌柜'), contains('月牙疤')));
      final nodes = {for (final node in workspace.worldNodes) node.title: node};
      expect(nodes.keys, unorderedEquals(['铜门', '铁门']));
      expect(nodes['铜门']!.ruleSummary, contains('白天必须开门'));
      expect(nodes['铜门']!.ruleSummary, isNot(contains('夜间必须熄灯')));
      expect(nodes['铁门']!.ruleSummary, contains('夜间必须熄灯'));
      expect(
        '${nodes['铁门']!.summary}\n${nodes['铁门']!.detail}',
        contains('摘下蓝灯罩'),
      );
    },
  );

  test(
    'keeps parent heading notes and file names as setting groups through export cycles',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_bug03_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '设定资料.md', '''
# 设定资料

## 北门夜禁

北门只在夜间关闭，牌子上写着红牌。

### 开门

北门挂红牌。

## 南门日禁

南门只在白天关闭，牌子上写着白牌。

### 开门

南门挂白牌。
''');
      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      var workspace = registry.resolve<AppWorkspaceStore>();
      var draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );

      void expectGroups(
        AppWorkspaceStore target,
        String phase, {
        bool expectParentNotes = true,
      }) {
        expect(target.worldNodes, hasLength(2), reason: phase);
        final nodes = target.worldNodes.toList();
        expect(nodes.map((node) => node.title).toList(), [
          '开门',
          '开门',
        ], reason: phase);
        final north = nodes.singleWhere(
          (node) => node.summary.contains('北门挂红牌'),
        );
        final south = nodes.singleWhere(
          (node) => node.summary.contains('南门挂白牌'),
        );
        final northChecks = <Matcher>[contains('分组：北门夜禁')];
        final southChecks = <Matcher>[contains('分组：南门日禁')];
        if (expectParentNotes) {
          northChecks.add(contains('分组说明：北门只在夜间关闭，牌子上写着红牌。'));
          southChecks.add(contains('分组说明：南门只在白天关闭，牌子上写着白牌。'));
        }
        expect(north.summary, allOf(northChecks), reason: phase);
        expect(south.summary, allOf(southChecks), reason: phase);
        expect(north.summary, isNot(contains('南门挂白牌')), reason: phase);
        expect(south.summary, isNot(contains('北门挂红牌')), reason: phase);
      }

      expectGroups(workspace, '初始导入');
      for (var cycle = 1; cycle <= 2; cycle++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_bug03_export_$cycle',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
        );
        final settingEntry = '${exported.bookTitle}/设定资料.md';
        final settingText = _readZipEntry(exported.zipPath, settingEntry);
        for (final marker in [
          '北门夜禁',
          '南门日禁',
          '北门只在夜间关闭，牌子上写着红牌。',
          '南门只在白天关闭，牌子上写着白牌。',
          '北门挂红牌。',
          '南门挂白牌。',
        ]) {
          expect(
            settingText,
            contains(marker),
            reason: '第 $cycle 轮导出应保留 $marker',
          );
        }
        final reimportPlan = await prepareExternalImportFromPaths([
          exported.zipPath,
        ]);
        final nextRegistry = createTestRegistry();
        addTearDown(nextRegistry.disposeAll);
        workspace = nextRegistry.resolve<AppWorkspaceStore>();
        draft = nextRegistry.resolve<AppDraftStore>();
        await applyExternalImportPlan(
          plan: reimportPlan,
          workspaceStore: workspace,
          draftStore: draft,
        );
        expectGroups(workspace, '第 $cycle 轮回导');
      }

      final separateRoot = Directory.systemTemp.createTempSync(
        'n0vel_bug03_files_',
      );
      addTearDown(() => separateRoot.deleteSync(recursive: true));
      _writeRelative(separateRoot, '设定资料/北门夜禁.md', '''
## 开门

北门挂红牌。
''');
      _writeRelative(separateRoot, '设定资料/南门日禁.md', '''
## 开门

南门挂白牌。
''');
      final separatePlan = await prepareExternalImportFromPaths([
        separateRoot.path,
      ]);
      final separateRegistry = createTestRegistry();
      addTearDown(separateRegistry.disposeAll);
      var separateWorkspace = separateRegistry.resolve<AppWorkspaceStore>();
      var separateDraft = separateRegistry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: separatePlan,
        workspaceStore: separateWorkspace,
        draftStore: separateDraft,
      );
      expectGroups(separateWorkspace, '独立文件导入', expectParentNotes: false);

      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_bug03_files_export_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: separateWorkspace,
        draftStore: separateDraft,
        outputDirectory: exportDir,
      );
      final reimportPlan = await prepareExternalImportFromPaths([
        exported.zipPath,
      ]);
      final nextRegistry = createTestRegistry();
      addTearDown(nextRegistry.disposeAll);
      separateWorkspace = nextRegistry.resolve<AppWorkspaceStore>();
      separateDraft = nextRegistry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: reimportPlan,
        workspaceStore: separateWorkspace,
        draftStore: separateDraft,
      );
      expectGroups(separateWorkspace, '独立文件导出回导', expectParentNotes: false);
    },
  );

  test(
    'keeps volumes and duplicate chapter names apart through export cycles',
    () async {
      final folderRoot = Directory.systemTemp.createTempSync('n0vel_bug04_');
      addTearDown(() => folderRoot.deleteSync(recursive: true));
      _writeRelative(folderRoot, '第一卷 海港/第一章 出发.md', '''
# 第一章 出发

甲段正文。
''');
      _writeRelative(folderRoot, '第一卷 海港/第二章 风浪.md', '''
# 第二章 风浪

乙段正文。
''');
      _writeRelative(folderRoot, '第二卷 故乡/第一章 出发.md', '''
# 第一章 出发

丙段正文。
''');
      _writeRelative(folderRoot, '第二卷 故乡/第二章 风浪.md', '''
# 第二章 风浪

丁段正文。
''');

      Future<({AppWorkspaceStore workspace, AppDraftStore draft})> importPath(
        String path,
      ) async {
        final plan = await prepareExternalImportFromPaths([path]);
        final chapters = [
          for (final item in plan.items)
            if (item.role == ImportedDocumentRole.manuscript) ...item.chapters,
        ];
        expect(chapters.map((chapter) => chapter.title).toList(), [
          '第一章 出发',
          '第二章 风浪',
          '第一章 出发',
          '第二章 风浪',
        ]);
        expect(chapters.map((chapter) => chapter.volumeTitle).toList(), [
          '第一卷 海港',
          '第一卷 海港',
          '第二卷 故乡',
          '第二卷 故乡',
        ]);
        expect(chapters.map((chapter) => chapter.body.trim()).toList(), [
          '甲段正文。',
          '乙段正文。',
          '丙段正文。',
          '丁段正文。',
        ]);
        final registry = createTestRegistry();
        addTearDown(registry.disposeAll);
        final workspace = registry.resolve<AppWorkspaceStore>();
        final draft = registry.resolve<AppDraftStore>();
        final result = await applyExternalImportPlan(
          plan: plan,
          workspaceStore: workspace,
          draftStore: draft,
        );
        expect(result.chapterCount, 4);
        return (workspace: workspace, draft: draft);
      }

      Future<void> expectVolumes(
        AppWorkspaceStore workspace,
        AppDraftStore draft,
        String phase,
      ) async {
        final scenes = workspace.scenes.toList();
        expect(scenes, hasLength(4), reason: phase);
        expect(scenes.map((scene) => scene.volumeTitle).toList(), [
          '第一卷 海港',
          '第一卷 海港',
          '第二卷 故乡',
          '第二卷 故乡',
        ], reason: phase);
        expect(scenes.map((scene) => scene.chapterOnlyLabel).toList(), [
          '第一卷 海港 · 第 1 章',
          '第一卷 海港 · 第 2 章',
          '第二卷 故乡 · 第 1 章',
          '第二卷 故乡 · 第 2 章',
        ], reason: phase);
        final bodies = <String>[];
        for (final scene in scenes) {
          bodies.add(
            (await draft.readTextForScope(
              '${workspace.currentProjectId}::${scene.id}',
            )).trim(),
          );
        }
        expect(bodies, ['甲段正文。', '乙段正文。', '丙段正文。', '丁段正文。'], reason: phase);
      }

      Future<List<String>> exportAndCheck(
        AppWorkspaceStore workspace,
        AppDraftStore draft,
        String phase,
      ) async {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_bug04_export_',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
        );
        final paths = _centralDirectoryPaths(File(exported.zipPath));
        final prefix = '${exported.bookTitle}/';
        final chapterPaths = paths
            .where((path) => path.startsWith('$prefix正文/'))
            .map((path) => path.substring(prefix.length))
            .toList();
        expect(
          chapterPaths,
          unorderedEquals([
            '正文/第一卷 海港/第一章 出发.md',
            '正文/第一卷 海港/第二章 风浪.md',
            '正文/第二卷 故乡/第一章 出发.md',
            '正文/第二卷 故乡/第二章 风浪.md',
          ]),
          reason: phase,
        );
        for (final relative in chapterPaths) {
          final text = _readZipEntry(exported.zipPath, '$prefix$relative');
          expect(text, contains('第'), reason: '$phase $relative');
        }
        final manifestText = _readZipEntry(
          exported.zipPath,
          '$prefix作品结构.json',
        );
        final manifest = jsonDecode(manifestText) as Map<String, Object?>;
        final files = (manifest['files'] as List).cast<Map<String, Object?>>();
        final manuscript = files
            .where((file) => file['role'] == 'manuscript')
            .toList();
        expect(manuscript, hasLength(4), reason: phase);
        expect(manuscript.map((file) => file['volume']).toList(), [
          '第一卷 海港',
          '第一卷 海港',
          '第二卷 故乡',
          '第二卷 故乡',
        ], reason: phase);
        expect(manuscript.map((file) => file['order']).toList(), [
          1,
          2,
          3,
          4,
        ], reason: phase);
        return [for (final path in chapterPaths) path];
      }

      var folder = await importPath(folderRoot.path);
      await expectVolumes(folder.workspace, folder.draft, '文件夹初始');
      for (var cycle = 1; cycle <= 2; cycle++) {
        await exportAndCheck(folder.workspace, folder.draft, '文件夹第 $cycle 轮导出');
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_bug04_reimport_$cycle',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: folder.workspace,
          draftStore: folder.draft,
          outputDirectory: exportDir,
        );
        folder = await importPath(exported.zipPath);
        await expectVolumes(folder.workspace, folder.draft, '文件夹第 $cycle 轮回导');
      }

      final singleRoot = Directory.systemTemp.createTempSync(
        'n0vel_bug07_single_',
      );
      addTearDown(() => singleRoot.deleteSync(recursive: true));
      _writeRelative(singleRoot, '作品.md', '''
# 第一卷 海港

## 第一章 出发

甲段正文。

## 第二章 风浪

乙段正文。

# 第二卷 故乡

## 第一章 出发

丙段正文。

## 第二章 风浪

丁段正文。
''');
      var single = await importPath(File('${singleRoot.path}/作品.md').path);
      await expectVolumes(single.workspace, single.draft, '单文件初始');
      final singleExportDir = Directory.systemTemp.createTempSync(
        'n0vel_bug07_export_',
      );
      addTearDown(() => singleExportDir.deleteSync(recursive: true));
      final singleExported = await exportProjectAsMarkdownZip(
        workspaceStore: single.workspace,
        draftStore: single.draft,
        outputDirectory: singleExportDir,
      );
      final singlePaths = _centralDirectoryPaths(File(singleExported.zipPath));
      expect(
        singlePaths.where((path) => path.contains('/正文/')).toList(),
        unorderedEquals([
          '${singleExported.bookTitle}/正文/第一卷 海港/第一章 出发.md',
          '${singleExported.bookTitle}/正文/第一卷 海港/第二章 风浪.md',
          '${singleExported.bookTitle}/正文/第二卷 故乡/第一章 出发.md',
          '${singleExported.bookTitle}/正文/第二卷 故乡/第二章 风浪.md',
        ]),
      );
      single = await importPath(singleExported.zipPath);
      await expectVolumes(single.workspace, single.draft, '单文件回导');
    },
  );

  test(
    'skips table-of-contents chapter entries while preserving real headings and empty chapters',
    () async {
      final chinese = splitManuscriptChapters('''
目录

第一章 出发
第二章 抵达
第三章 归来

第一章 出发

甲段。

第二章 抵达

乙段。

第三章 归来

丙段。
''', fallbackTitle: '作品');
      expect(chinese.map((chapter) => chapter.title).toList(), [
        '第一章 出发',
        '第二章 抵达',
        '第三章 归来',
      ]);
      expect(chinese.map((chapter) => chapter.body.trim()).toList(), [
        '甲段。',
        '乙段。',
        '丙段。',
      ]);

      final english = splitManuscriptChapters('''
CONTENTS

CHAPTER I. Down the Rabbit-Hole
CHAPTER II. The Pool of Tears
CHAPTER III. A Caucus-Race and a Long Tale

CHAPTER I.

Down the Rabbit-Hole

Alice was beginning.

CHAPTER II.

The Pool of Tears

Curiouser and curiouser.

CHAPTER III.

A Caucus-Race and a Long Tale

They were indeed a queer-looking party.
''', fallbackTitle: 'Alice');
      expect(english.map((chapter) => chapter.title).toList(), [
        'CHAPTER I.',
        'CHAPTER II.',
        'CHAPTER III.',
      ]);
      expect(english[0].body, contains('Alice was beginning.'));
      expect(english[1].body, contains('Curiouser and curiouser.'));
      expect(english[2].body, contains('queer-looking party'));
      expect(
        english.map((chapter) => chapter.body).join('\n'),
        isNot(contains('CONTENTS')),
      );

      final roman = splitManuscriptChapters('''
Chapter I. 开端

正文一。

Chapter II. 转折

正文二。
''', fallbackTitle: 'Roman');
      expect(roman.map((chapter) => chapter.title).toList(), [
        'Chapter I. 开端',
        'Chapter II. 转折',
      ]);
      expect(roman.map((chapter) => chapter.body.trim()).toList(), [
        '正文一。',
        '正文二。',
      ]);

      final keepEmpty = splitManuscriptChapters('''
目录

第一章 开篇
第二章 空章
第三章 收束

第一章 开篇

甲段。

第二章 空章

第三章 收束

丙段。
''', fallbackTitle: '空章');
      expect(keepEmpty.map((chapter) => chapter.title).toList(), [
        '第一章 开篇',
        '第二章 空章',
        '第三章 收束',
      ]);
      expect(keepEmpty[1].body.trim(), isEmpty);
      expect(keepEmpty[2].body.trim(), '丙段。');

      final root = Directory.systemTemp.createTempSync('n0vel_bug05_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '作品.md', '''
目录

第一章 出发
第二章 抵达
第三章 归来

第一章 出发

甲段。

第二章 抵达

乙段。

第三章 归来

丙段。
''');
      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      var workspace = registry.resolve<AppWorkspaceStore>();
      var draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(workspace.scenes, hasLength(3));
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_bug05_export_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      final reimportPlan = await prepareExternalImportFromPaths([
        exported.zipPath,
      ]);
      expect(reimportPlan.chapterCount, 3);
      final nextRegistry = createTestRegistry();
      addTearDown(nextRegistry.disposeAll);
      workspace = nextRegistry.resolve<AppWorkspaceStore>();
      draft = nextRegistry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: reimportPlan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(workspace.scenes, hasLength(3));
    },
  );

  test(
    'keeps same-level special headings as chapters through export cycles',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_bug06_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '作品.md', '''
# 序章 雾港

雾港的早晨。

# 第一章 开船

船离港了。

# 第2章 旧桥

桥边有雾。

# Chapter III. A Letter

A letter arrives.

# 第四章 回港

回到港口。

信封里藏着那枚铜钱。

# 番外 老秦

那天老秦没上船。
''');
      const expectedTitles = [
        '序章 雾港',
        '第一章 开船',
        '第2章 旧桥',
        'Chapter III. A Letter',
        '第四章 回港',
        '番外 老秦',
      ];
      final plan = await prepareExternalImportFromPaths([root.path]);
      final chapters = [
        for (final item in plan.items)
          if (item.role == ImportedDocumentRole.manuscript) ...item.chapters,
      ];
      expect(chapters.map((chapter) => chapter.title).toList(), expectedTitles);
      expect(chapters[0].body, contains('雾港的早晨。'));
      expect(chapters[1].body, contains('船离港了。'));
      expect(chapters[2].body, contains('桥边有雾。'));
      expect(chapters[3].body, contains('A letter arrives.'));
      expect(chapters[4].body.trim(), endsWith('信封里藏着那枚铜钱。'));
      expect(chapters[4].body, isNot(contains('番外')));
      expect(chapters[4].body, isNot(contains('那天老秦没上船')));
      expect(chapters[5].body, contains('那天老秦没上船。'));

      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      var workspace = registry.resolve<AppWorkspaceStore>();
      var draft = registry.resolve<AppDraftStore>();
      final result = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(result.chapterCount, 6);
      expect(workspace.scenes, hasLength(6));
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_bug06_export_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      final reimportPlan = await prepareExternalImportFromPaths([
        exported.zipPath,
      ]);
      final reimportedChapters = [
        for (final item in reimportPlan.items)
          if (item.role == ImportedDocumentRole.manuscript) ...item.chapters,
      ];
      expect(
        reimportedChapters.map((chapter) => chapter.title).toList(),
        expectedTitles,
      );
      final nextRegistry = createTestRegistry();
      addTearDown(nextRegistry.disposeAll);
      workspace = nextRegistry.resolve<AppWorkspaceStore>();
      draft = nextRegistry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: reimportPlan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(workspace.scenes, hasLength(6));
    },
  );

  test(
    'keeps relationship notes as supplements instead of character cards',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_bug08_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '人物设定.md', '''
# 人物设定

## 有些话只肯跟另一个人讲

林小满欠宋慈的钱，一直没还。

## 人物表

| 姓名 | 身份 |
| --- | --- |
| 林小满 | 学徒 |
| 宋慈 | 掌柜 |
''');
      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      var workspace = registry.resolve<AppWorkspaceStore>();
      var draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );

      void expectCards(
        AppWorkspaceStore target,
        String phase, {
        String heading = '有些话只肯跟另一个人讲',
      }) {
        expect(target.characters, hasLength(2), reason: phase);
        expect(
          target.characters.map((item) => item.name),
          unorderedEquals(['林小满', '宋慈']),
          reason: phase,
        );
        final worldText = target.worldNodes
            .map((node) => '${node.title}\n${node.summary}')
            .join('\n\n');
        expect(
          RegExp('林小满欠宋慈的钱').allMatches(worldText).length,
          1,
          reason: '$phase 关系说明应保留一次',
        );
        expect(worldText, contains(heading), reason: phase);
      }

      expectCards(workspace, '初始导入');
      for (var cycle = 1; cycle <= 2; cycle++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_bug08_export_$cycle',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
        );
        final reimportPlan = await prepareExternalImportFromPaths([
          exported.zipPath,
        ]);
        final nextRegistry = createTestRegistry();
        addTearDown(nextRegistry.disposeAll);
        workspace = nextRegistry.resolve<AppWorkspaceStore>();
        draft = nextRegistry.resolve<AppDraftStore>();
        await applyExternalImportPlan(
          plan: reimportPlan,
          workspaceStore: workspace,
          draftStore: draft,
        );
        expectCards(workspace, '第 $cycle 轮回导');
      }

      final renamedRoot = Directory.systemTemp.createTempSync(
        'n0vel_bug08_renamed_',
      );
      addTearDown(() => renamedRoot.deleteSync(recursive: true));
      _writeRelative(renamedRoot, '人物设定.md', '''
# 人物设定

## 人物关系

林小满欠宋慈的钱，一直没还。

## 人物表

| 姓名 | 身份 |
| --- | --- |
| 林小满 | 学徒 |
| 宋慈 | 掌柜 |
''');
      final renamedPlan = await prepareExternalImportFromPaths([
        renamedRoot.path,
      ]);
      final renamedRegistry = createTestRegistry();
      addTearDown(renamedRegistry.disposeAll);
      final renamedWorkspace = renamedRegistry.resolve<AppWorkspaceStore>();
      final renamedDraft = renamedRegistry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: renamedPlan,
        workspaceStore: renamedWorkspace,
        draftStore: renamedDraft,
      );
      expectCards(renamedWorkspace, '关系标题导入', heading: '人物关系');

      final longNameRoot = Directory.systemTemp.createTempSync(
        'n0vel_bug08_names_',
      );
      addTearDown(() => longNameRoot.deleteSync(recursive: true));
      _writeRelative(longNameRoot, '人物设定.md', '''
# 人物设定

## 欧阳修远诸葛长夜

长姓角色。

## 柳青禾

| 身份 | 备注 |
| --- | --- |
| 信使 | 戴铜铃。 |

## Agent 07

| 身份 | 备注 |
| --- | --- |
| 联络人 | 只说编号。 |
''');
      final namesPlan = await prepareExternalImportFromPaths([
        longNameRoot.path,
      ]);
      final namesRegistry = createTestRegistry();
      addTearDown(namesRegistry.disposeAll);
      final namesWorkspace = namesRegistry.resolve<AppWorkspaceStore>();
      final namesDraft = namesRegistry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: namesPlan,
        workspaceStore: namesWorkspace,
        draftStore: namesDraft,
      );
      expect(
        namesWorkspace.characters.map((item) => item.name),
        containsAll(['欧阳修远诸葛长夜', '柳青禾', 'Agent 07']),
      );
    },
  );

  test(
    'does not repeat the file-name heading for single character files through export cycles',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_bug09_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '人物设定/宋慈.md', '''
# 宋慈

## 身份

掌柜。

## 旧事

掌柜欠钱。
''');
      _writeRelative(root, '人物设定/林小满.md', '''
# 林小满

## 身份

学徒。

## 旧事

学徒画圈。
''');
      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      var workspace = registry.resolve<AppWorkspaceStore>();
      var draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );

      void expectCharacters(AppWorkspaceStore target, String phase) {
        expect(target.characters, hasLength(2), reason: phase);
        final characters = {
          for (final item in target.characters) item.name: item,
        };
        expect(characters.keys, unorderedEquals(['宋慈', '林小满']), reason: phase);
        for (final name in ['宋慈', '林小满']) {
          expect(
            characters[name]!.summary,
            isNot(contains(name)),
            reason: '$phase $name 正文不应重复姓名',
          );
          expect(characters[name]!.summary, contains('身份'), reason: phase);
          expect(characters[name]!.summary, contains('旧事'), reason: phase);
        }
        expect(characters['宋慈']!.summary, contains('掌柜欠钱'), reason: phase);
        expect(characters['林小满']!.summary, contains('学徒画圈'), reason: phase);
      }

      expectCharacters(workspace, '初始导入');
      for (var cycle = 1; cycle <= 2; cycle++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_bug09_export_$cycle',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
        );
        final characterEntry = '${exported.bookTitle}/人物设定.md';
        final characterText = _readZipEntry(exported.zipPath, characterEntry);
        expect(
          RegExp('### 宋慈').allMatches(characterText).length,
          1,
          reason: '第 $cycle 轮导出宋慈只应有一个标题',
        );
        expect(
          RegExp('### 林小满').allMatches(characterText).length,
          1,
          reason: '第 $cycle 轮导出林小满只应有一个标题',
        );
        expect(characterText, isNot(contains('#### 宋慈')));
        expect(characterText, isNot(contains('#### 林小满')));
        expect(characterText, contains('身份'));
        expect(characterText, contains('旧事'));
        final reimportPlan = await prepareExternalImportFromPaths([
          exported.zipPath,
        ]);
        final nextRegistry = createTestRegistry();
        addTearDown(nextRegistry.disposeAll);
        workspace = nextRegistry.resolve<AppWorkspaceStore>();
        draft = nextRegistry.resolve<AppDraftStore>();
        await applyExternalImportPlan(
          plan: reimportPlan,
          workspaceStore: workspace,
          draftStore: draft,
        );
        expectCharacters(workspace, '第 $cycle 轮回导');
      }
    },
  );

  test('does not split nested special headings inside a chapter', () async {
    final nested = splitManuscriptChapters('''
# 第一章 开船

船离港了。

### 番外 老秦

那天老秦没上船。
''', fallbackTitle: '作品');
    expect(nested, hasLength(1));
    expect(nested.single.title, '第一章 开船');
    expect(nested.single.body, contains('船离港了。'));
    expect(nested.single.body, contains('那天老秦没上船。'));

    final onlySpecial = splitManuscriptChapters('''
### 番外 老秦

那天老秦没上船。
''', fallbackTitle: '作品');
    expect(onlySpecial.map((chapter) => chapter.title).toList(), ['番外 老秦']);
    expect(onlySpecial.single.body, contains('那天老秦没上船。'));
  });

  test(
    'keeps h1 parent groups and source filenames for named single setting files',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_bug03_h1_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '设定资料/北门夜禁.md', '''
# 北门夜禁

北门只在夜间落锁。

## 开门

北门挂红牌。
''');
      _writeRelative(root, '设定资料/南门日禁.md', '''
# 南门日禁

南门只在白天落锁。

## 开门

南门挂白牌。
''');
      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(workspace.worldNodes, hasLength(2));
      final nodes = workspace.worldNodes.toList();
      final north = nodes.singleWhere((node) => node.summary.contains('北门挂红牌'));
      final south = nodes.singleWhere((node) => node.summary.contains('南门挂白牌'));
      expect(north.summary, contains('分组：北门夜禁'));
      expect(north.summary, contains('分组说明：北门只在夜间落锁。'));
      expect(north.summary, isNot(contains('南门')));
      expect(south.summary, contains('分组：南门日禁'));
      expect(south.summary, contains('分组说明：南门只在白天落锁。'));
      expect(south.summary, isNot(contains('北门')));

      final frontmatterRoot = Directory.systemTemp.createTempSync(
        'n0vel_bug03_frontmatter_',
      );
      addTearDown(() => frontmatterRoot.deleteSync(recursive: true));
      _writeRelative(frontmatterRoot, '设定资料/北门夜禁.md', '''
---
name: 开门
---

北门挂红牌。
''');
      _writeRelative(frontmatterRoot, '设定资料/南门日禁.md', '''
---
name: 开门
---

南门挂白牌。
''');
      final frontmatterPlan = await prepareExternalImportFromPaths([
        frontmatterRoot.path,
      ]);
      final frontmatterRegistry = createTestRegistry();
      addTearDown(frontmatterRegistry.disposeAll);
      final frontmatterWorkspace = frontmatterRegistry
          .resolve<AppWorkspaceStore>();
      final frontmatterDraft = frontmatterRegistry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: frontmatterPlan,
        workspaceStore: frontmatterWorkspace,
        draftStore: frontmatterDraft,
      );
      expect(frontmatterWorkspace.worldNodes, hasLength(2));
      final frontmatterNodes = frontmatterWorkspace.worldNodes.toList();
      expect(frontmatterNodes.map((node) => node.title).toList(), ['开门', '开门']);
      final frontNorth = frontmatterNodes.singleWhere(
        (node) => node.summary.contains('北门挂红牌'),
      );
      final frontSouth = frontmatterNodes.singleWhere(
        (node) => node.summary.contains('南门挂白牌'),
      );
      expect(frontNorth.summary, contains('分组：北门夜禁'));
      expect(frontNorth.summary, isNot(contains('南门日禁')));
      expect(frontSouth.summary, contains('分组：南门日禁'));
      expect(frontSouth.summary, isNot(contains('北门夜禁')));
    },
  );

  test(
    'reports ambiguous leading empty chapters and lets the author keep or skip them',
    () async {
      const text = '''
目录

第一章 起航
第二章 暗礁
第四章 余波

第一章 起航

甲段。

第二章 暗礁

乙段。
''';
      final detailed = splitManuscriptChaptersDetailed(
        text,
        fallbackTitle: '作品',
      );
      expect(detailed.tocInfo.skippedTocTitles, ['第一章 起航', '第二章 暗礁']);
      expect(detailed.tocInfo.ambiguousLeadingTitles, ['第四章 余波']);
      expect(detailed.chapters.map((chapter) => chapter.title).toList(), [
        '第四章 余波',
        '第一章 起航',
        '第二章 暗礁',
      ]);

      const item = ImportedDocumentItem(
        sourceName: '作品.md',
        content: text,
        role: ImportedDocumentRole.manuscript,
      );
      expect(item.manuscriptTocInfo.skippedTocTitles, ['第一章 起航', '第二章 暗礁']);
      expect(item.manuscriptTocInfo.ambiguousLeadingTitles, ['第四章 余波']);
      final kept = item.copyWith(keepSkippedTocChapters: true);
      expect(kept.chapters.map((chapter) => chapter.title).toList(), [
        '第一章 起航',
        '第二章 暗礁',
        '第四章 余波',
        '第一章 起航',
        '第二章 暗礁',
      ]);
      expect(kept.chapters.any((chapter) => chapter.title == '序言'), isFalse);
      final skipped = item.copyWith(skipAmbiguousLeadingTocChapters: true);
      expect(skipped.chapters.map((chapter) => chapter.title).toList(), [
        '第一章 起航',
        '第二章 暗礁',
      ]);
      expect(skipped.chapters.map((chapter) => chapter.body.trim()).toList(), [
        '甲段。',
        '乙段。',
      ]);

      const intentionalBlank = ImportedDocumentItem(
        sourceName: '留白.md',
        content: '''
# 第一章 留白

# 第二章 启程

正文。
''',
        role: ImportedDocumentRole.manuscript,
      );
      expect(intentionalBlank.manuscriptTocInfo.ambiguousLeadingTitles, [
        '第一章 留白',
      ]);
      expect(intentionalBlank.chapters, hasLength(2));
      expect(
        intentionalBlank
            .copyWith(skipAmbiguousLeadingTocChapters: true)
            .chapters
            .map((chapter) => chapter.title)
            .toList(),
        ['第二章 启程'],
      );

      final middleBlank = splitManuscriptChaptersDetailed('''
# 第一章 启程

甲段。

# 第二章 留白

# 第三章 归港

丙段。
''', fallbackTitle: '作品');
      expect(middleBlank.tocInfo.hasSkippedToc, isFalse);
      expect(middleBlank.tocInfo.hasAmbiguousLeading, isFalse);
      expect(middleBlank.chapters, hasLength(3));
      expect(middleBlank.chapters[1].body.trim(), isEmpty);
    },
  );

  testWidgets(
    'preview dialog lets the author confirm table-of-contents chapter decisions',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final dir = Directory.systemTemp.createTempSync('n0vel_preview_toc_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/作品.md')
        ..writeAsStringSync('''
目录

第一章 起航
第二章 暗礁

第一章 起航

甲段。

第二章 暗礁

乙段。
''');
      final plan = await prepareExternalImportFromFiles([file]);
      ExternalImportPlan? selected;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                key: const ValueKey<String>('open-import-preview'),
                onPressed: () async {
                  selected = await showExternalImportPreviewDialog(
                    context,
                    initialPlan: plan,
                  );
                },
                child: const Text('打开预览'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('open-import-preview')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('已跳过 2 条目录条目'), findsOneWidget);
      expect(find.textContaining('识别到 2 章'), findsOneWidget);
      final keepToc = find.byKey(
        const ValueKey<String>('external-import-keep-toc-0'),
      );
      expect(keepToc, findsOneWidget);
      await tester.tap(keepToc);
      await tester.pumpAndSettle();
      expect(find.textContaining('识别到 4 章'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('external-import-confirm-button')),
      );
      await tester.pumpAndSettle();
      expect(selected, isNotNull);
      expect(selected!.items.single.keepSkippedTocChapters, isTrue);
      expect(selected!.items.single.chapters, hasLength(4));
    },
  );

  test(
    'keeps note-like, accented and underscored character names and skips guide files',
    () async {
      final guideRoot = Directory.systemTemp.createTempSync(
        'n0vel_char_guide_',
      );
      addTearDown(() => guideRoot.deleteSync(recursive: true));
      _writeRelative(guideRoot, 'characters/主要人物.md', '''
# 主要人物

| 姓名 | 身份 |
| --- | --- |
| 林小满 | 学徒 |
| 宋慈 | 掌柜 |
''');
      final guidePlan = await prepareExternalImportFromPaths([guideRoot.path]);
      final guideRegistry = createTestRegistry();
      addTearDown(guideRegistry.disposeAll);
      final guideWorkspace = guideRegistry.resolve<AppWorkspaceStore>();
      await applyExternalImportPlan(
        plan: guidePlan,
        workspaceStore: guideWorkspace,
        draftStore: guideRegistry.resolve<AppDraftStore>(),
      );
      expect(
        guideWorkspace.characters.map((item) => item.name),
        unorderedEquals(['林小满', '宋慈']),
      );

      final namesRoot = Directory.systemTemp.createTempSync(
        'n0vel_char_name_edges_',
      );
      addTearDown(() => namesRoot.deleteSync(recursive: true));
      _writeRelative(namesRoot, '人物设定.md', '''
# 人物设定

### 注释灵

账房。

### 补充能源塔

灯塔。

### 注意牌

门房。

### Jöhn Müller

信使。

### Agent_07

联络人。
''');
      final namesPlan = await prepareExternalImportFromPaths([namesRoot.path]);
      final namesRegistry = createTestRegistry();
      addTearDown(namesRegistry.disposeAll);
      final namesWorkspace = namesRegistry.resolve<AppWorkspaceStore>();
      await applyExternalImportPlan(
        plan: namesPlan,
        workspaceStore: namesWorkspace,
        draftStore: namesRegistry.resolve<AppDraftStore>(),
      );
      expect(
        namesWorkspace.characters.map((item) => item.name),
        unorderedEquals(['注释灵', '补充能源塔', '注意牌', 'Jöhn Müller', 'Agent_07']),
      );
    },
  );

  test(
    'keeps annotations bound to the matching volume when chapter titles repeat',
    () async {
      final sourceRegistry = createTestRegistry();
      addTearDown(sourceRegistry.disposeAll);
      final workspace = sourceRegistry.resolve<AppWorkspaceStore>();
      final draft = sourceRegistry.resolve<AppDraftStore>();
      final marks = sourceRegistry.resolve<QuickMarkStore>();
      workspace.createProject(projectName: '分卷批注');
      workspace.createScene(
        '第一章 出发',
        chapterLabel: '第 1 章',
        volumeTitle: '第一卷 海港',
      );
      draft.updateText('甲段。');
      workspace.createScene(
        '第一章 出发',
        chapterLabel: '第 1 章',
        volumeTitle: '第二卷 故乡',
      );
      const secondBody = '丙段。';
      draft.updateText(secondBody);
      await draft.flushPersistence();
      await marks.addAnnotation(
        category: QuickMarkCategory.typo,
        documentText: secondBody,
        startOffset: 0,
        endOffset: 2,
        note: '第二卷标记',
      );

      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_volume_marks_export_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
        quickMarkStore: marks,
      );
      final plan = await prepareExternalImportFromPaths([exported.zipPath]);
      expect(plan.annotationScenes, hasLength(1));
      expect(plan.annotationScenes.single.volumeTitle, '第二卷 故乡');

      final targetRegistry = createTestRegistry();
      addTearDown(targetRegistry.disposeAll);
      final targetWorkspace = targetRegistry.resolve<AppWorkspaceStore>();
      final targetDraft = targetRegistry.resolve<AppDraftStore>();
      final targetMarks = targetRegistry.resolve<QuickMarkStore>();
      final imported = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: targetWorkspace,
        draftStore: targetDraft,
        quickMarkStore: targetMarks,
      );
      expect(imported.annotationCount, 1);
      final scenes = targetWorkspace.scenes.toList();
      expect(scenes, hasLength(2));
      expect(
        targetMarks.annotationsForScene(
          '${imported.project.id}::${scenes[0].id}',
        ),
        isEmpty,
      );
      final restored = targetMarks.annotationsForScene(
        '${imported.project.id}::${scenes[1].id}',
      );
      expect(restored, hasLength(1));
      expect(restored.single.note, '第二卷标记');
    },
  );

  test(
    'recognizes volume folders with a manuscript prefix and underscores',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_volume_prefix_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '正文_第1卷_海港/第1章 开船.md', '甲船离岸。');
      _writeRelative(root, '正文_第1卷_海港/第2章 旧桥.md', '乙船进港。');
      _writeRelative(root, '正文_第2卷_故乡/第1章 归港.md', '丙船靠岸。');
      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      final scenes = workspace.scenes.toList();
      expect(scenes, hasLength(3));
      expect(scenes.map((scene) => scene.volumeTitle).toList(), [
        '第1卷 海港',
        '第1卷 海港',
        '第2卷 故乡',
      ]);
      expect(scenes.map((scene) => scene.chapterLabel).toList(), [
        '第 1 章',
        '第 2 章',
        '第 1 章',
      ]);

      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_volume_prefix_export_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      final nextPlan = await prepareExternalImportFromPaths([exported.zipPath]);
      final nextRegistry = createTestRegistry();
      addTearDown(nextRegistry.disposeAll);
      final nextWorkspace = nextRegistry.resolve<AppWorkspaceStore>();
      await applyExternalImportPlan(
        plan: nextPlan,
        workspaceStore: nextWorkspace,
        draftStore: nextRegistry.resolve<AppDraftStore>(),
      );
      expect(nextWorkspace.scenes.map((scene) => scene.volumeTitle).toList(), [
        '第1卷 海港',
        '第1卷 海港',
        '第2卷 故乡',
      ]);
    },
  );

  test(
    'keeps the normalized volume when a prefixed volume folder is imported alone',
    () async {
      final root = Directory.systemTemp.createTempSync(
        'n0vel_volume_prefix_direct_',
      );
      addTearDown(() => root.deleteSync(recursive: true));
      final volumeDir = Directory('${root.path}/正文_第1卷_海港')
        ..createSync(recursive: true);
      _writeRelative(volumeDir, '第1章 开船.md', '甲船离岸。');
      _writeRelative(volumeDir, '第2章 旧桥.md', '乙船进港。');
      final plan = await prepareExternalImportFromPaths([volumeDir.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: registry.resolve<AppDraftStore>(),
      );
      expect(workspace.scenes.map((scene) => scene.volumeTitle).toList(), [
        '第1卷 海港',
        '第1卷 海港',
      ]);
    },
  );

  test(
    'keeps relationship subsection headings out of character cards',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_rel_subheads_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '人物设定.md', '''
# 人物设定

## 人物表

| 姓名 | 身份 |
| --- | --- |
| 陆沉 | 船工 |
| 白鸦 | 记者 |
| 钱老墨 | 老掌柜 |

## 人物关系

### 陆沉和老蔡没能吃完一顿饭

两个人都没来得及吃饭。

### 白鸦想在车站听见自己

广播响了。

## 有些话只肯跟另一个人讲

### 从五数到一的五个人

五个人都没说话。
''');
      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(
        workspace.characters.map((item) => item.name),
        unorderedEquals(['陆沉', '白鸦', '钱老墨']),
      );
      final supplementalText = workspace.worldNodes
          .where((node) => node.type == '补充资料')
          .map((node) => node.summary)
          .join('\n');
      expect(supplementalText, contains('两个人都没来得及吃饭。'));
      expect(supplementalText, contains('广播响了。'));
      expect(supplementalText, contains('五个人都没说话。'));
      expect(supplementalText, contains('陆沉和老蔡没能吃完一顿饭'));
    },
  );

  test(
    'stores detailed outline group notes once and restores them for each chapter',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_detail_group_');
      addTearDown(() => root.deleteSync(recursive: true));
      const groupNote = '全卷线索：有人在船底刻了三个字。';
      _writeRelative(root, '细纲.md', '''
# 细纲

## 第一卷 雾港

$groupNote

### 第1章 开船

甲船离岸。

### 第2章 旧桥

乙船进港。

## 第二卷 故乡

归乡线索：旧桥还在。

### 第1章 归港

丙船靠岸。
''');
      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      var workspace = registry.resolve<AppWorkspaceStore>();
      var draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );

      void expectGroupStoredOnce(AppWorkspaceStore current) {
        final chapters = current.worldNodes
            .where((node) => node.type == '细纲')
            .toList();
        expect(chapters.map((node) => node.title), [
          '第1章 开船',
          '第2章 旧桥',
          '第1章 归港',
        ]);
        final groupNodes = current.worldNodes
            .where((node) => node.type == '细纲分组')
            .toList();
        expect(groupNodes.map((node) => node.title), ['第一卷 雾港', '第二卷 故乡']);
        expect(groupNodes.first.summary, groupNote);
        expect(groupNodes.last.summary, '归乡线索：旧桥还在。');
        expect(
          current.worldNodes.where((node) => node.summary.contains(groupNote)),
          hasLength(1),
        );
        expect(
          current.worldNodes.where(
            (node) => node.summary.contains('归乡线索：旧桥还在。'),
          ),
          hasLength(1),
        );
        for (final chapter in chapters) {
          expect(chapter.summary, isNot(contains('全卷线索')));
          expect(chapter.summary, isNot(contains('归乡线索')));
          expect(chapter.summary, contains('分组：'));
        }
        expect(
          chapters.map((node) => node.summary).join('\n'),
          contains('甲船离岸。'),
        );
        expect(
          chapters.map((node) => node.summary).join('\n'),
          contains('乙船进港。'),
        );
        expect(
          chapters.map((node) => node.summary).join('\n'),
          contains('丙船靠岸。'),
        );
      }

      expectGroupStoredOnce(workspace);
      for (var cycle = 0; cycle < 3; cycle++) {
        final exportDir = Directory.systemTemp.createTempSync(
          'n0vel_detail_group_export_',
        );
        addTearDown(() => exportDir.deleteSync(recursive: true));
        final exported = await exportProjectAsMarkdownZip(
          workspaceStore: workspace,
          draftStore: draft,
          outputDirectory: exportDir,
        );
        final detailPath = _centralDirectoryPaths(
          File(exported.zipPath),
        ).singleWhere((path) => path.endsWith('/细纲.md'));
        final detail = _readZipEntry(exported.zipPath, detailPath);
        expect(groupNote.allMatches(detail), hasLength(1));
        expect('归乡线索：旧桥还在。'.allMatches(detail), hasLength(1));
        expect(detail, contains('## 第一卷 雾港'));
        expect(detail, contains('### 第1章 开船'));
        expect(detail, contains('甲船离岸。'));
        expect(detail, contains('乙船进港。'));
        expect(detail, contains('丙船靠岸。'));
        expect(detail, isNot(contains('- 分组：')));

        final nextPlan = await prepareExternalImportFromPaths([
          exported.zipPath,
        ]);
        final nextRegistry = createTestRegistry();
        addTearDown(nextRegistry.disposeAll);
        final nextWorkspace = nextRegistry.resolve<AppWorkspaceStore>();
        final nextDraft = nextRegistry.resolve<AppDraftStore>();
        await applyExternalImportPlan(
          plan: nextPlan,
          workspaceStore: nextWorkspace,
          draftStore: nextDraft,
        );
        expectGroupStoredOnce(nextWorkspace);
        workspace = nextWorkspace;
        draft = nextDraft;
      }
    },
  );

  test(
    'removes duplicated legacy detailed outline group notes on import',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_detail_legacy_');
      addTearDown(() => root.deleteSync(recursive: true));
      const groupNote = '全卷线索：有人在船底刻了三个字。';
      _writeRelative(root, '细纲.md', '''
# 细纲

### 第1章 开船

- 分类：细纲

- 分组：第一卷 雾港

甲船离岸。

- 分组说明：$groupNote

### 第2章 旧桥

- 分类：细纲

- 分组：第一卷 雾港

乙船进港。

- 分组说明：$groupNote
''');
      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      final chapters = workspace.worldNodes
          .where((node) => node.type == '细纲')
          .toList();
      expect(chapters, hasLength(2));
      final groupNodes = workspace.worldNodes
          .where((node) => node.type == '细纲分组')
          .toList();
      expect(groupNodes, hasLength(1));
      expect(groupNodes.single.title, '第一卷 雾港');
      expect(groupNodes.single.summary, groupNote);
      expect(
        workspace.worldNodes.where((node) => node.summary.contains(groupNote)),
        hasLength(1),
      );
      expect(
        chapters.map((node) => node.summary).join('\n'),
        allOf(contains('甲船离岸。'), contains('乙船进港。')),
      );

      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_detail_legacy_export_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      final detailPath = _centralDirectoryPaths(
        File(exported.zipPath),
      ).singleWhere((path) => path.endsWith('/细纲.md'));
      final detail = _readZipEntry(exported.zipPath, detailPath);
      expect(groupNote.allMatches(detail), hasLength(1));
      expect(detail, contains('甲船离岸。'));
      expect(detail, contains('乙船进港。'));
    },
  );

  test(
    'keeps nested detailed outline chapters when the exported file is imported alone',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_detail_nested_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '细纲.md', '''
# 细纲

## 第一册 海港

册导语：雾港旧事。

### 第1卷 雾港

全卷线索：船底刻字。

#### 第1章 开船

甲船离岸。

#### 第2章 旧桥

乙船进港。

### 第2卷 远航

远航说明：潮水变了。

#### 第1章 起航

丙船出发。

## 第二册 故乡

### 第3卷 归途

归途说明：桥还在。

#### 第1章 归港

丁船回港。
''');
      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );
      expect(
        workspace.worldNodes
            .where((node) => node.type == '细纲')
            .map((node) => node.title),
        ['第1章 开船', '第2章 旧桥', '第1章 起航', '第1章 归港'],
      );

      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_detail_nested_export_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      final detailPath = _centralDirectoryPaths(
        File(exported.zipPath),
      ).singleWhere((path) => path.endsWith('/细纲.md'));
      final detail = _readZipEntry(exported.zipPath, detailPath);
      final standaloneRoot = Directory.systemTemp.createTempSync(
        'n0vel_detail_standalone_',
      );
      addTearDown(() => standaloneRoot.deleteSync(recursive: true));
      final standaloneFile = File('${standaloneRoot.path}/细纲.md')
        ..writeAsStringSync(detail);

      final standalonePlan = await prepareExternalImportFromPaths([
        standaloneFile.path,
      ]);
      final standaloneRegistry = createTestRegistry();
      addTearDown(standaloneRegistry.disposeAll);
      final standaloneWorkspace = standaloneRegistry
          .resolve<AppWorkspaceStore>();
      final standaloneDraft = standaloneRegistry.resolve<AppDraftStore>();
      await applyExternalImportPlan(
        plan: standalonePlan,
        workspaceStore: standaloneWorkspace,
        draftStore: standaloneDraft,
      );
      final chapters = standaloneWorkspace.worldNodes
          .where((node) => node.type == '细纲')
          .toList();
      expect(chapters.map((node) => node.title), [
        '第1章 开船',
        '第2章 旧桥',
        '第1章 起航',
        '第1章 归港',
      ]);
      final first = chapters.singleWhere((node) => node.title == '第1章 开船');
      expect(first.summary, contains('甲船离岸。'));
      expect(first.summary, isNot(contains('乙船进港。')));
      final last = chapters.singleWhere((node) => node.title == '第1章 归港');
      expect(last.summary, contains('丁船回港。'));
      final groupNotes = standaloneWorkspace.worldNodes
          .where((node) => node.type == '细纲分组')
          .map((node) => node.summary)
          .join('\n');
      expect(groupNotes, contains('全卷线索：船底刻字。'));
      expect(groupNotes, contains('册导语：雾港旧事。'));
    },
  );

  test(
    'keeps mixed-level detailed outline chapters separate with their groups',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_mixed_outline_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '细纲.md', '''
# 细纲

## 第一卷 海港

### 第1章 启航

第一章正文。

### 第2章 旧桥

第二章正文。

## 第二卷 故乡

### 上篇

#### 第3章 归来

第三章正文。

#### 第4章 重逢

第四章正文。
''');
      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: registry.resolve<AppDraftStore>(),
      );
      final chapters = workspace.worldNodes
          .where((node) => node.type == '细纲')
          .toList();
      expect(chapters.map((node) => node.title), [
        '第1章 启航',
        '第2章 旧桥',
        '第3章 归来',
        '第4章 重逢',
      ]);
      expect(chapters[0].summary, contains('第一章正文。'));
      expect(chapters[0].summary, contains('分组：第一卷 海港'));
      expect(chapters[0].summary, isNot(contains('第二章正文。')));
      expect(chapters[1].summary, contains('第二章正文。'));
      expect(chapters[1].summary, contains('分组：第一卷 海港'));
      expect(chapters[2].summary, contains('第三章正文。'));
      expect(chapters[2].summary, contains('分组：第二卷 故乡 / 上篇'));
      expect(chapters[3].summary, contains('第四章正文。'));
      expect(chapters[3].summary, contains('分组：第二卷 故乡 / 上篇'));
      expect(
        workspace.worldNodes.any(
          (node) => node.type == '细纲' && node.title == '细纲',
        ),
        isFalse,
      );
    },
  );

  test(
    'keeps character cards under relationship-named group headings',
    () async {
      for (final groupTitle in ['与主角有亲属关系的人', '主角的家人']) {
        final root = Directory.systemTemp.createTempSync('n0vel_rel_group_');
        addTearDown(() => root.deleteSync(recursive: true));
        _writeRelative(root, '人物设定.md', '''
# 人物设定

## $groupTitle

### 赵平

- 身份：主角父亲
- 备注：退休教师，沉默寡言。

### 赵岚

- 身份：主角母亲
- 备注：医院护士。

### 赵阳

- 身份：主角妹妹
- 备注：大学生。
''');
        final plan = await prepareExternalImportFromPaths([root.path]);
        final registry = createTestRegistry();
        addTearDown(registry.disposeAll);
        final workspace = registry.resolve<AppWorkspaceStore>();
        await applyExternalImportPlan(
          plan: plan,
          workspaceStore: workspace,
          draftStore: registry.resolve<AppDraftStore>(),
        );
        expect(
          workspace.characters.map((item) => item.name),
          unorderedEquals(['赵平', '赵岚', '赵阳']),
          reason: groupTitle,
        );
        final supplementalText = workspace.worldNodes
            .where((node) => node.type == '补充资料')
            .map((node) => node.summary)
            .join('\n');
        expect(supplementalText, isNot(contains('赵平')), reason: groupTitle);
        expect(supplementalText, isNot(contains('赵岚')), reason: groupTitle);
        expect(supplementalText, isNot(contains('赵阳')), reason: groupTitle);
        final father = workspace.characters.singleWhere(
          (item) => item.name == '赵平',
        );
        expect(father.summary, contains('身份：主角父亲'));
        expect(father.note, contains('退休教师'));
      }
    },
  );

  test(
    'preserves relationship parties when relationship notes use nested headings',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_rel_parties_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '人物设定.md', '''
# 人物设定

## 人物表

| 姓名 | 身份 |
| --- | --- |
| 陆沉 | 船工 |
| 老蔡 | 账房 |
| 白鸦 | 记者 |

## 人物关系

### 陆沉与老蔡

#### 约定

每月初一还钱。

### 白鸦与老蔡

#### 约定

每周日去车站。
''');
      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: registry.resolve<AppDraftStore>(),
      );
      expect(
        workspace.characters.map((item) => item.name),
        unorderedEquals(['陆沉', '老蔡', '白鸦']),
      );
      final supplementalText = workspace.worldNodes
          .where((node) => node.type == '补充资料')
          .map((node) => node.summary)
          .join('\n');
      expect(supplementalText, contains('陆沉与老蔡\n约定\n每月初一还钱。'));
      expect(supplementalText, contains('白鸦与老蔡\n约定\n每周日去车站。'));
    },
  );

  test(
    'finds the volume folder when chapters sit in an extra nested folder',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_volume_nested_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '正文/第1卷 海港/定稿/第1章 开船.md', '甲船离岸。');
      _writeRelative(root, '正文/第1卷 海港/定稿/第2章 旧桥.md', '乙船进港。');
      _writeRelative(root, '正文/第2卷 故乡/定稿/第1章 归港.md', '丙船靠岸。');
      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: registry.resolve<AppDraftStore>(),
      );
      final scenes = workspace.scenes.toList();
      expect(scenes, hasLength(3));
      expect(scenes.map((scene) => scene.volumeTitle).toList(), [
        '第1卷 海港',
        '第1卷 海港',
        '第2卷 故乡',
      ]);
      expect(scenes.map((scene) => scene.volumeTitle), isNot(contains('定稿')));
    },
  );

  test(
    'recognizes varied relationship headings without creating character cards',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_rel_varied_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRelative(root, '人物设定.md', '''
# 人物设定

## 人物表

| 姓名 | 身份 |
| --- | --- |
| 陆沉 | 船工 |
| 老蔡 | 账房 |
| 白鸦 | 记者 |

## 人物关系梳理

### 陆沉和老蔡没能吃完一顿饭

两个人都没来得及吃饭。

### 白鸦想在车站听见自己

广播响了。
''');
      final plan = await prepareExternalImportFromPaths([root.path]);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: registry.resolve<AppDraftStore>(),
      );
      expect(
        workspace.characters.map((item) => item.name),
        unorderedEquals(['陆沉', '老蔡', '白鸦']),
      );
      final supplementalText = workspace.worldNodes
          .where((node) => node.type == '补充资料')
          .map((node) => node.summary)
          .join('\n');
      expect(supplementalText, contains('陆沉和老蔡没能吃完一顿饭'));
      expect(supplementalText, contains('两个人都没来得及吃饭。'));
      expect(supplementalText, contains('白鸦想在车站听见自己'));
      expect(supplementalText, contains('广播响了。'));
    },
  );

  test(
    'imports many chapters without per-chapter draft events or scene switches',
    () async {
      final root = Directory.systemTemp.createTempSync('n0vel_bulk_import_');
      addTearDown(() => root.deleteSync(recursive: true));
      for (var i = 1; i <= 12; i++) {
        _writeRelative(root, '正文/第$i章 标题$i.md', '# 第$i章 标题$i\n\n本章正文$i。\n');
      }
      final plan = await prepareExternalImportFromPaths([root.path]);
      expect(plan.chapterCount, 12);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final bus = registry.resolve<AppEventBus>();
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      final draftEvents = <DraftUpdatedEvent>[];
      final sceneChanges = <SceneChangedEvent>[];
      final subscriptions = [
        bus.listen<DraftUpdatedEvent>(draftEvents.add),
        bus.listen<SceneChangedEvent>(sceneChanges.add),
      ];
      addTearDown(() async {
        for (final subscription in subscriptions) {
          await subscription.cancel();
        }
      });

      final imported = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );

      expect(imported.chapterCount, 12);
      expect(draftEvents, isEmpty);
      expect(sceneChanges, hasLength(1));
      expect(sceneChanges.single.sceneId, workspace.scenes.first.id);
      expect(workspace.currentScene.id, workspace.scenes.first.id);
      expect(draft.snapshot.text, contains('本章正文1。'));
      expect(workspace.scenes, hasLength(12));
      for (var i = 0; i < workspace.scenes.length; i++) {
        final scopeId = '${imported.project.id}::${workspace.scenes[i].id}';
        expect(
          await draft.readTextForScope(scopeId),
          contains('本章正文${i + 1}。'),
        );
      }
    },
  );

  test(
    'parseWorldDocument keeps ### 摘要 as field heading instead of separate world entry',
    () {
      final parsed = parseWorldDocument('''
# 世界观

## 雾港法则

### 摘要
雾港法则总述。

### 规则
夜禁不可出港。
''', fallbackTitle: '世界观');
      expect(parsed.entries, hasLength(1));
      expect(parsed.entries.single.title, '雾港法则');
      expect(parsed.entries.single.summary, contains('雾港法则总述。'));
      expect(parsed.entries.single.ruleSummary, contains('夜禁不可出港。'));
    },
  );

  test(
    'inferDocumentRole prefers nearest character or world directory over outer manuscript ancestor',
    () {
      expect(
        inferDocumentRole('林默.md', '主角背景', fullPath: '/work/小说正文/人物/林默.md'),
        ImportedDocumentRole.characterSetting,
      );
      expect(
        inferDocumentRole(
          '雾港.md',
          '规则',
          fullPath: '/work/chapters/world/雾港.md',
        ),
        ImportedDocumentRole.worldSetting,
      );
      expect(
        inferDocumentRole('第一章.md', '正文内容。', fullPath: '/work/正文/第一卷/第一章.md'),
        ImportedDocumentRole.manuscript,
      );
    },
  );

  test(
    'normalizeChapterLabel trims separator after Chinese chapter number',
    () {
      expect(normalizeChapterLabel('第1章：标题'), '第01章 标题');
      expect(normalizeChapterLabel('第3节：码头'), '第03节 码头');
    },
  );

  test(
    'table rows wider than header preserve extra cells for character and world tables',
    () {
      final character = parseCharacterDocument('''
# 人物设定

| 姓名 | 身份 |
| --- | --- |
| 陆沉 | 船工 | 持有铜钥匙 |
''', fallbackName: '人物设定');
      expect(character.entries, hasLength(1));
      expect(character.entries.single.name, '陆沉');
      expect(character.entries.single.role, '船工');
      expect(character.entries.single.summary, contains('持有铜钥匙'));

      final world = parseWorldDocument('''
# 世界观

| 名称 | 分类 |
| --- | --- |
| 雾港 | 地点 | 夜间封港 |
''', fallbackTitle: '世界观');
      expect(world.entries, hasLength(1));
      expect(world.entries.single.title, '雾港');
      expect(world.entries.single.type, '地点');
      expect(world.entries.single.summary, contains('夜间封港'));
    },
  );

  test(
    'world table with no handled rows does not register empty group node',
    () {
      final parsed = parseWorldDocument(
        '''
# 细纲

## 第一卷 海港

卷导语。

| 名称 | 说明 |
| --- | --- |
|  |  |

## 第1章 启航

起航正文。
''',
        fallbackTitle: '细纲',
        separateGroupNotes: true,
        detailedOutline: true,
      );
      expect(parsed.groups, isEmpty);
      expect(parsed.entries.map((entry) => entry.title), contains('第1章 启航'));
    },
  );

  test(
    'character and world tables append trailing note rows to the last unclassified row',
    () {
      final character = parseCharacterDocument('''
# 人物设定

| 姓名 | 角色 | 备注 |
| --- | --- | --- |
|  | 守门人 | 未归类说明 |
|  |  | 追加备注 |
''', fallbackName: '人物设定');
      expect(character.entries, isEmpty);
      expect(character.unclassifiedRows, hasLength(1));
      expect(character.unclassifiedRows.single.rowNumber, 1);
      expect(character.unclassifiedRows.single.summary, contains('守门人'));
      expect(character.unclassifiedRows.single.summary, contains('未归类说明'));
      expect(character.unclassifiedRows.single.summary, contains('追加备注'));

      final world = parseWorldDocument('''
# 世界观

| 名称 | 分类 | 备注 |
| --- | --- | --- |
|  | 地点 | 未归类说明 |
|  |  | 追加备注 |
''', fallbackTitle: '世界观');
      expect(world.entries, isEmpty);
      expect(world.unclassifiedRows, hasLength(1));
      final unclassified = world.unclassifiedRows.single;
      expect(unclassified.rowNumber, 1);
      expect(unclassified.summary, contains('地点'));
      expect(unclassified.summary, contains('未归类说明'));
      expect(unclassified.summary, contains('追加备注'));
      expect(unclassified.entry.type, '地点');
      expect(unclassified.entry.summary, contains('未归类说明'));
      expect(unclassified.entry.summary, contains('追加备注'));
    },
  );
}

Future<Map<String, Object?>> _cycleSnapshot({
  required AppWorkspaceStore workspace,
  required AppDraftStore draft,
  required QuickMarkStore marks,
  required SubSceneStore subScenes,
  required DialogueSpeakerStore dialogue,
}) async {
  final projectId = workspace.currentProjectId;
  final scenes = workspace.scenes.toList();
  final sceneSnapshots = <Map<String, Object?>>[];
  final subSceneTitles = <String>[];
  final reviewContents = <String>[];
  final dialogueClasses = <String>[];
  final annotationNotes = <String>[];
  for (final scene in scenes) {
    final scopeId = '$projectId::${scene.id}';
    sceneSnapshots.add({
      'title': scene.title,
      'chapterLabel': scene.chapterLabel,
      'summary': scene.summary,
      'body': await draft.readTextForScope(scopeId),
    });
    for (final subScene in subScenes.subScenesForScope(scopeId)) {
      subSceneTitles.add(subScene.title);
      expect(subScene.anchor.quotedText, isNotEmpty);
    }
    for (final review in subScenes.reviewsForScope(scopeId)) {
      reviewContents.add(
        '${review.category.name}|${review.reviewer}|${review.content}',
      );
    }
    for (final override in dialogue.overridesForScope(scopeId)) {
      dialogueClasses.add(
        '${override.classification.name}|${override.speakerName}|${override.anchor.quotedText}',
      );
    }
    for (final annotation in marks.annotationsForScene(scopeId)) {
      annotationNotes.add(
        '${annotation.category.name}|${annotation.status.name}|${annotation.note}|${annotation.anchor.quotedText}',
      );
    }
  }
  final characters = workspace.characters.toList()
    ..sort((left, right) => left.name.compareTo(right.name));
  final worldNodes = workspace.worldNodes.toList()
    ..sort((left, right) => left.title.compareTo(right.title));
  return {
    'characterCount': characters.length,
    'characters': [
      for (final character in characters)
        {
          'name': character.name,
          'role': character.role,
          'need': character.need,
          'note': character.note,
          'summary': character.summary,
          'referenceSummary': character.referenceSummary,
        },
    ],
    'worldNodes': [
      for (final node in worldNodes)
        {
          'title': node.title,
          'type': node.type,
          'location': node.location,
          'detail': node.detail,
          'summary': node.summary,
          'ruleSummary': node.ruleSummary,
          'referenceSummary': node.referenceSummary,
        },
    ],
    'scenes': sceneSnapshots,
    'subSceneTitles': subSceneTitles,
    'reviewContents': reviewContents,
    'dialogueClasses': dialogueClasses,
    'annotationNotes': annotationNotes,
  };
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

void _writeRelative(Directory root, String relativePath, String content) {
  final file = File('${root.path}/$relativePath');
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}

String _readZipEntry(String zipPath, String entryPath) {
  final result = Process.runSync(
    'unzip',
    ['-p', zipPath, entryPath],
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  if (result.exitCode != 0) {
    throw StateError('failed to read $entryPath: ${result.stderr}');
  }
  return result.stdout as String;
}

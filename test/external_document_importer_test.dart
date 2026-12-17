import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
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
import 'package:novel_writer/features/import_export/data/markdown_zip_exporter.dart';
import 'package:novel_writer/features/import_export/data/standard_format_exporter.dart';
import 'package:novel_writer/features/import_export/presentation/project_import_export_page.dart';
import 'package:novel_writer/features/workbench/data/quick_mark_store.dart';
import 'package:novel_writer/features/workbench/domain/quick_mark_models.dart';

import 'test_support/test_registry.dart';

void main() {
  tearDown(() {
    debugLocalFilePickerOverride = null;
    debugExportDirectoryPickerOverride = null;
  });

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

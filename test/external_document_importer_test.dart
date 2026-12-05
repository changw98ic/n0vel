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
import 'package:novel_writer/features/import_export/data/markdown_zip_exporter.dart';
import 'package:novel_writer/features/import_export/presentation/project_import_export_page.dart';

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
      sourceWorkspace.createScene('第一章 暗潮', chapterLabel: '第 1 章');
      sourceDraft.updateText('码头石阶发冷。\n\n海风卷起旧账页。');
      await sourceDraft.flushPersistence();

      sourceWorkspace.createScene('第二章 船票', chapterLabel: '第 2 章');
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
    final file = File('${dir.path}/月潮.md');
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

    final plan = await prepareExternalImportFromFiles([file]);
    expect(plan.items, hasLength(4));
    expect(plan.chapterCount, 1);
    expect(plan.characterCount, 1);
    expect(plan.worldSettingCount, 1);
    expect(plan.outlineCount, 1);
  });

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
}

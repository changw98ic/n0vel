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

import 'test_support/test_registry.dart';

void main() {
  tearDown(() {
    debugLocalFilePickerOverride = null;
  });

  test(
    'classifies multi-file folder into manuscript, outline, detailed outline, characters, and world settings',
    () async {
      final dir = await Directory.systemTemp.createTemp('n0vel_ext_import_');
      addTearDown(() => dir.delete(recursive: true));

      await File('${dir.path}/总纲.md').writeAsString('一场跨海追查账本的悬疑长篇。');
      await File('${dir.path}/分场细纲.md').writeAsString('### 第一幕\n码头接头与船票线索。');
      await File(
        '${dir.path}/人物设定.md',
      ).writeAsString('### 林澄\n海关巡查员，行事冷静。\n\n### 陈督察\n港务局老刑警。');
      await File('${dir.path}/世界观设定.md').writeAsString('### 北栈房\n旧港区的货物中转仓库。');
      await File(
        '${dir.path}/正文.txt',
      ).writeAsString('第一章 暗潮\n码头石阶发冷。\n\n第二章 船票\n印泥还未干透。');

      final files = await collectSupportedTextFiles([dir.path]);
      final plan = await prepareExternalImportFromFiles(
        files,
        suggestedTitle: '暗港账本',
      );

      expect(plan.bookTitle, '暗港账本');
      expect(plan.chapterCount, 2);
      expect(plan.outlineCount, 2);
      expect(plan.characterCount, 1);
      expect(plan.worldSettingCount, 1);

      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();

      final result = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
      );

      expect(result.project.title, '暗港账本');
      expect(result.project.summary, contains('悬疑长篇'));
      expect(result.chapterCount, 2);
      expect(result.characterCount, 2);
      expect(result.worldNodeCount, 2);
      expect(workspace.scenes.map((s) => s.title).toList(), [
        '第一章 暗潮',
        '第二章 船票',
      ]);
      expect(draft.snapshot.text, contains('码头石阶发冷'));
    },
  );

  test('splits standard exported markdown sections automatically', () async {
    final dir = await Directory.systemTemp.createTemp('n0vel_md_split_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/月潮.md');
    await file.writeAsString('''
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

  testWidgets('import preview dialog lets user reclassify and import', (
    tester,
  ) async {
    registerAppRoutes();
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final dir = Directory.systemTemp.createTempSync('n0vel_ui_import_');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/notes.txt').writeAsStringSync('### 盐霜规则\n退潮后盐霜会留下足迹。');
    File('${dir.path}/第1章.txt').writeAsStringSync('第一章 码头\n潮水退去。');

    debugLocalFilePickerOverride = ({required bool pickFolder}) async => [
      dir.path,
    ];

    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);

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

    expect(find.textContaining('开发中'), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey<String>('external-import-pick-folder')),
    );
    await tester.pumpAndSettle();

    expect(find.text('导入预览与分类确认'), findsOneWidget);
    // Reclassify notes.txt (index 0) from manuscript to worldSetting
    await tester.tap(
      find.byKey(const ValueKey<String>('external-import-role-0')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('设定资料').last);
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('external-import-confirm-button')),
    );
    await tester.pumpAndSettle();

    final workspace = registry.resolve<AppWorkspaceStore>();
    expect(workspace.projects, hasLength(1));
    expect(workspace.scenes, hasLength(1));
    expect(workspace.worldNodes, hasLength(1));
  });
}

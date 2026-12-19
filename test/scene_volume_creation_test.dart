import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/domain/chapter_outline_matcher.dart';
import 'package:novel_writer/features/import_export/data/external_document_importer.dart';
import 'package:novel_writer/features/import_export/data/markdown_zip_exporter.dart';
import 'package:novel_writer/features/scenes/presentation/scene_management_dialogs.dart';

import 'test_support/test_registry.dart';

void main() {
  test('new chapter inherits volume from matched detailed outline group', () {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '细纲分卷');
    final outline = _addOutline(
      workspace,
      title: '第71章 算不出133的计算器',
      body: '计算器失灵。',
      groupPath: '第3卷 七号坏批',
    );
    workspace.createScene(
      '第1章 起点',
      chapterLabel: '第 1 章',
      volumeTitle: '第1卷 启程',
    );

    final matches = workspace.matchOutlineCandidatesForTitle(
      '第七十一章 算不出133的计算器',
    );
    expect(matches, hasLength(1));
    final match = matches.single;
    expect(match.nodeId, outline.id);
    expect(match.groupPath, '第3卷 七号坏批');
    expect(match.volumeTitle, '第3卷 七号坏批');
    expect(match.body, '计算器失灵。');
    expect(
      workspace.availableVolumeTitles,
      containsAllInOrder(['第1卷 启程', '第3卷 七号坏批']),
    );

    workspace.createScene('第七十一章 算不出133的计算器');
    final scene = workspace.currentScene;
    expect(scene.volumeTitle, '第3卷 七号坏批');
    expect(scene.chapterOnlyLabel, startsWith('第3卷 七号坏批 · '));
    expect(scene.summary, '计算器失灵。');
    final linked = workspace.worldNodes.singleWhere(
      (node) => node.id == outline.id,
    );
    expect(linked.linkedSceneIds, contains(scene.id));
    expect(workspace.pinnedOutlineNodeIdForScene(scene.id), outline.id);
  });

  test('new chapter creation respects volume and outline choices', () {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '新章选项');
    final outline = _addOutline(
      workspace,
      title: '第3章 家书',
      body: '信到了。',
      groupPath: '第二卷 故乡 / 上篇',
    );
    workspace.createScene(
      '第1章 出发',
      chapterLabel: '第 1 章',
      volumeTitle: '第一卷 海港',
    );

    workspace.createScene('第3章 家书', volumeTitle: '');
    final unscoped = workspace.currentScene;
    expect(unscoped.volumeTitle, isEmpty);
    expect(unscoped.summary, '信到了。');
    expect(workspace.pinnedOutlineNodeIdForScene(unscoped.id), outline.id);
    expect(
      workspace.worldNodes
          .singleWhere((node) => node.id == outline.id)
          .linkedSceneIds,
      contains(unscoped.id),
    );

    final overrideOutline = _addOutline(
      workspace,
      title: '第4章 换卷',
      body: '换到另一卷。',
      groupPath: '第二卷 故乡',
    );
    workspace.createScene(
      '第4章 换卷',
      volumeTitle: '第一卷 海港',
      pinMatchedOutline: false,
    );
    final overridden = workspace.currentScene;
    expect(overridden.volumeTitle, '第一卷 海港');
    expect(overridden.summary, '换到另一卷。');
    expect(workspace.pinnedOutlineNodeIdForScene(overridden.id), isNull);
    expect(
      workspace.worldNodes
          .singleWhere((node) => node.id == overrideOutline.id)
          .linkedSceneIds,
      contains(overridden.id),
    );

    final ignoredOutline = _addOutline(
      workspace,
      title: '第5章 无关联',
      body: '不会自动带入。',
      groupPath: '第二卷 故乡',
    );
    workspace.createScene('第5章 无关联', volumeTitle: '', matchOutline: false);
    final ignored = workspace.currentScene;
    expect(ignored.volumeTitle, isEmpty);
    expect(ignored.summary, isEmpty);
    expect(workspace.pinnedOutlineNodeIdForScene(ignored.id), isNull);
    expect(
      workspace.worldNodes
          .singleWhere((node) => node.id == ignoredOutline.id)
          .linkedSceneIds,
      isNot(contains(ignored.id)),
    );
  });

  test('manual chapter label with combined volume keeps volume separately', () {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '手动分卷');
    workspace.createScene('第3章 家书', chapterLabel: '第 3 章');

    workspace.updateCurrentSceneChapterLabel('第二卷 故乡 · 第3章');
    var scene = workspace.currentScene;
    expect(scene.chapterLabel, '第3章');
    expect(scene.volumeTitle, '第二卷 故乡');
    expect(scene.chapterOnlyLabel, '第二卷 故乡 · 第3章');

    workspace.updateCurrentSceneLocation(
      chapterLabel: '第4章 回家',
      volumeTitle: '第一卷 海港',
    );
    scene = workspace.currentScene;
    expect(scene.chapterLabel, '第4章 回家');
    expect(scene.volumeTitle, '第一卷 海港');
    expect(scene.chapterOnlyLabel, '第一卷 海港 · 第4章 回家');

    workspace.updateCurrentSceneLocation(
      chapterLabel: '第二卷 故乡 · 第3章',
      volumeTitle: '第一卷 海港',
    );
    scene = workspace.currentScene;
    expect(scene.chapterLabel, '第3章');
    expect(scene.volumeTitle, '第二卷 故乡');
  });

  test('SceneRecord.fromJson preserves explicit volume and chapter label', () {
    final explicit = SceneRecord.fromJson({
      'id': 'scene-explicit',
      'chapterLabel': '第 1 章',
      'volumeTitle': '第一卷 海港',
      'title': '出发',
      'summary': '',
      'writingStatus': 'drafting',
    });
    expect(explicit.volumeTitle, '第一卷 海港');
    expect(explicit.chapterLabel, '第 1 章');
    expect(explicit.toJson()['volumeTitle'], '第一卷 海港');

    final withTitleSeparator = SceneRecord.fromJson({
      'id': 'scene-title-separator',
      'chapterLabel': '第3章 · 家书',
      'title': '第3章 家书',
      'summary': '',
      'writingStatus': 'drafting',
    });
    expect(withTitleSeparator.volumeTitle, isEmpty);
    expect(withTitleSeparator.chapterLabel, '第3章 · 家书');
  });

  test(
    'export and re-import keeps manually assigned volume and chapter label',
    () async {
      final exportDir = Directory.systemTemp.createTempSync('n0vel_vol_rt_');
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '故乡记');
      workspace.createScene(
        '第1章 启程',
        chapterLabel: '第 1 章',
        volumeTitle: '第一卷 海港',
      );
      await draft.updateTextAndPersist('第一章正文。');
      workspace.createScene(
        '第2章 归港',
        chapterLabel: '第 2 章',
        volumeTitle: '第一卷 海港',
      );
      await draft.updateTextAndPersist('第二章正文。');
      workspace.createScene('第3章 家书', chapterLabel: '第 3 章');
      workspace.updateCurrentSceneChapterLabel('第二卷 故乡 · 第3章');
      await draft.updateTextAndPersist('第三章正文。');

      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      final paths = _centralDirectoryPaths(File(exported.zipPath));
      expect(
        paths,
        containsAll([
          '故乡记/正文/第一卷 海港/第1章 启程.md',
          '故乡记/正文/第一卷 海港/第2章 归港.md',
          '故乡记/正文/第二卷 故乡/第3章 家书.md',
        ]),
      );
      expect(
        paths.where((path) => RegExp(r'^故乡记/正文/[^/]+\.md$').hasMatch(path)),
        isEmpty,
      );

      final plan = await prepareExternalImportFromPaths([exported.zipPath]);
      final chapters = [
        for (final item in plan.items)
          if (item.role == ImportedDocumentRole.manuscript) ...item.chapters,
      ];
      expect(chapters.map((chapter) => chapter.volumeTitle).toList(), [
        '第一卷 海港',
        '第一卷 海港',
        '第二卷 故乡',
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
      expect(targetWorkspace.scenes.map((scene) => scene.title).toList(), [
        '第1章 启程',
        '第2章 归港',
        '第3章 家书',
      ]);
      expect(
        targetWorkspace.scenes.map((scene) => scene.volumeTitle).toList(),
        ['第一卷 海港', '第一卷 海港', '第二卷 故乡'],
      );
      final last = targetWorkspace.scenes.last;
      expect(last.chapterOnlyLabel, contains('第二卷 故乡'));
      expect(last.chapterLabel, isNot(contains('故乡')));
      expect(imported.chapterCount, 3);
    },
  );

  testWidgets(
    'new scene dialog shows matched outline, auto-fills volume and allows pin toggle',
    (tester) async {
      await _setLargeSurface(tester);
      NewSceneDialogResult? result;
      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showNewSceneDialog(
            context,
            volumeOptions: const ['第一卷 海港', '第二卷 故乡'],
            matchOutlineCandidates: _outlineCandidates,
            fieldKey: const ValueKey<String>('test-new-scene-title'),
          );
        },
        openButtonKey: const ValueKey<String>('test-open-new-scene'),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('test-open-new-scene')),
      );
      await tester.pumpAndSettle();
      final confirm = find.byKey(NewSceneDialogKeys.confirmButton);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

      await tester.enterText(
        find.byKey(const ValueKey<String>('test-new-scene-title')),
        '第3章 家书',
      );
      await tester.pump();
      expect(find.text('关联细纲'), findsOneWidget);
      expect(find.byKey(NewSceneDialogKeys.outlineStatus), findsOneWidget);
      expect(find.text('已找到「第3章 家书」'), findsOneWidget);
      expect(find.text('固定显示本章细纲'), findsOneWidget);
      final dropdown = tester.widget<DropdownButton<String>>(
        find.byKey(NewSceneDialogKeys.volumeField),
      );
      expect(dropdown.value, '第二卷 故乡');
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
      expect(
        tester
            .widget<CheckboxListTile>(find.byKey(NewSceneDialogKeys.pinOutline))
            .value,
        isTrue,
      );
      await tester.tap(find.byKey(NewSceneDialogKeys.pinOutline));
      await tester.pump();
      expect(
        tester
            .widget<CheckboxListTile>(find.byKey(NewSceneDialogKeys.pinOutline))
            .value,
        isFalse,
      );
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.title, '第3章 家书');
      expect(result!.volumeTitle, '第二卷 故乡');
      expect(result!.associateOutline, isTrue);
      expect(result!.pinOutline, isFalse);
    },
  );

  testWidgets(
    'new scene dialog creates an unscoped chapter when no outline matches',
    (tester) async {
      await _setLargeSurface(tester);
      NewSceneDialogResult? result;
      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showNewSceneDialog(
            context,
            volumeOptions: const ['第一卷 海港'],
            matchOutlineCandidates: _outlineCandidates,
            fieldKey: const ValueKey<String>('test-new-scene-title'),
          );
        },
        openButtonKey: const ValueKey<String>('test-open-new-scene'),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('test-open-new-scene')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('test-new-scene-title')),
        '第5章 未规划',
      );
      await tester.pump();
      expect(find.text('关联细纲'), findsNothing);
      expect(find.textContaining('未匹配到细纲'), findsOneWidget);
      final dropdown = tester.widget<DropdownButton<String>>(
        find.byKey(NewSceneDialogKeys.volumeField),
      );
      expect(dropdown.value, '');
      await tester.tap(find.byKey(NewSceneDialogKeys.confirmButton));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.title, '第5章 未规划');
      expect(result!.volumeTitle, isEmpty);
      expect(result!.associateOutline, isFalse);
      expect(result!.pinOutline, isFalse);
    },
  );

  testWidgets(
    'new scene dialog lets the author override volume, create a custom volume and disable outline association',
    (tester) async {
      await _setLargeSurface(tester);
      NewSceneDialogResult? result;
      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showNewSceneDialog(
            context,
            volumeOptions: const ['第一卷 海港', '第二卷 故乡'],
            matchOutlineCandidates: _outlineCandidates,
            fieldKey: const ValueKey<String>('test-new-scene-title'),
          );
        },
        openButtonKey: const ValueKey<String>('test-open-new-scene'),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('test-open-new-scene')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('test-new-scene-title')),
        '第3章 家书',
      );
      await tester.pump();
      await tester.tap(find.byKey(NewSceneDialogKeys.volumeField));
      await tester.pumpAndSettle();
      await tester.tap(find.text('新建分卷…').last);
      await tester.pumpAndSettle();
      expect(find.byKey(NewSceneDialogKeys.customVolumeField), findsOneWidget);
      await tester.enterText(
        find.byKey(NewSceneDialogKeys.customVolumeField),
        '第三卷 远行',
      );
      await tester.pump();
      await tester.tap(find.byKey(NewSceneDialogKeys.associateOutline));
      await tester.pump();
      expect(
        tester
            .widget<CheckboxListTile>(find.byKey(NewSceneDialogKeys.pinOutline))
            .onChanged,
        isNull,
      );
      await tester.tap(find.byKey(NewSceneDialogKeys.confirmButton));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.volumeTitle, '第三卷 远行');
      expect(result!.associateOutline, isFalse);
      expect(result!.pinOutline, isFalse);
    },
  );
}

List<ChapterOutlineMatch> _outlineCandidates(String title) {
  if (title.trim() != '第3章 家书') return const [];
  return const [
    ChapterOutlineMatch(
      title: '第3章 家书',
      body: '信到了。',
      nodeId: 'outline-home-letter',
      groupPath: '第二卷 故乡 / 上篇',
      volumeTitle: '第二卷 故乡',
    ),
  ];
}

WorldNodeRecord _addOutline(
  AppWorkspaceStore workspace, {
  required String title,
  required String body,
  required String groupPath,
}) {
  final created = workspace.createWorldNode()!;
  workspace.updateWorldNode(
    nodeId: created.id,
    title: title,
    type: '细纲',
    summary: '$body\n\n- 分组：$groupPath',
  );
  return workspace.worldNodes.singleWhere((node) => node.id == created.id);
}

Future<void> _setLargeSurface(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpDialogHost(
  WidgetTester tester, {
  required Future<void> Function(BuildContext context) onOpen,
  required Key openButtonKey,
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (context) => MaterialButton(
            key: openButtonKey,
            onPressed: () => onOpen(context),
            child: const Text('打开新建章节'),
          ),
        ),
      ),
    ),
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

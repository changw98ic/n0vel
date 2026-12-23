import 'dart:convert';
import 'dart:io';
import 'dart:ui' show CheckedState, SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/navigation/app_navigator.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/import_export/data/external_document_importer.dart';
import 'package:novel_writer/features/import_export/data/standard_format_exporter.dart';
import 'package:novel_writer/features/import_export/presentation/annotation_placement_dialog.dart';
import 'package:novel_writer/features/import_export/presentation/external_import_preview_dialog.dart';
import 'package:novel_writer/features/import_export/presentation/import_export_components.dart';
import 'package:novel_writer/features/import_export/presentation/project_import_export_page.dart';

import 'test_support/test_registry.dart';

const _quote = '知道了。';
const _ambiguousBody = '开场白。\n甲说：“知道了。”\n\n乙说：“知道了。”\n收束。';

class _PageHarness {
  const _PageHarness({required this.registry, required this.workspace});

  final ServiceRegistry registry;
  final AppWorkspaceStore workspace;
}

class _PreviewLaunch {
  ExternalImportPlan? result;
  bool completed = false;
}

class _PlacementLaunch {
  Map<String, int?>? result;
  bool completed = false;
}

Future<_PageHarness> _pumpImportPage(
  WidgetTester tester, {
  Size size = const Size(1280, 720),
  void Function(ServiceRegistry registry)? seed,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final registry = createTestRegistry();
  addTearDown(registry.disposeAll);
  seed?.call(registry);
  final workspace = registry.resolve<AppWorkspaceStore>();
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
  return _PageHarness(registry: registry, workspace: workspace);
}

Future<_PreviewLaunch> _openPreviewDialog(
  WidgetTester tester,
  ExternalImportPlan initialPlan, {
  Size size = const Size(1280, 720),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final launch = _PreviewLaunch();
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: FilledButton(
              onPressed: () async {
                launch.result = await showExternalImportPreviewDialog(
                  context,
                  initialPlan: initialPlan,
                );
                launch.completed = true;
              },
              child: const Text('打开预览'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开预览'));
  await tester.pumpAndSettle();
  return launch;
}

ImportedAnnotationPlacementPrompt _prompt({
  required String key,
  String note = '第二条',
}) => ImportedAnnotationPlacementPrompt(
  key: key,
  sceneTitle: '第一章 对白',
  chapterLabel: '第 1 章',
  volumeTitle: '第二卷 故乡',
  note: note,
  quotedText: _quote,
  candidates: const [
    ImportedTextRangeCandidate(
      startOffset: 10,
      endOffset: 14,
      snippet: '甲说【知道了。】',
    ),
    ImportedTextRangeCandidate(
      startOffset: 30,
      endOffset: 34,
      snippet: '乙说【知道了。】',
    ),
  ],
);

Future<_PlacementLaunch> _openPlacementDialog(
  WidgetTester tester,
  List<ImportedAnnotationPlacementPrompt> prompts, {
  Size size = const Size(1280, 720),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final launch = _PlacementLaunch();
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: FilledButton(
              onPressed: () async {
                launch.result = await showImportedAnnotationPlacementDialog(
                  context,
                  prompts: prompts,
                );
                launch.completed = true;
              },
              child: const Text('打开确认'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开确认'));
  await tester.pumpAndSettle();
  return launch;
}

String? _statusMessage(WidgetTester tester) => tester
    .widget<Text>(find.byKey(ProjectImportExportPage.statusMessageKey))
    .data;

Future<void> _startImport(WidgetTester tester, String path) async {
  await tester.enterText(
    find.byKey(const ValueKey<String>('external-import-path-field')),
    path,
  );
  await tester.tap(
    find.byKey(const ValueKey<String>('external-import-preview-button')),
  );
  await tester.pumpAndSettle();
}

Directory _simpleManuscriptRoot() {
  final root = Directory.systemTemp.createTempSync('n0vel_cleanup_simple_');
  addTearDown(() => root.deleteSync(recursive: true));
  File('${root.path}/第一章 开端.md').writeAsStringSync('开场文字。\n\n第二段。');
  return root;
}

void _writeRelative(Directory root, String relativePath, String content) {
  final file = File('${root.path}/$relativePath');
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}

Directory _ambiguousAnnotationRoot() {
  final root = Directory.systemTemp.createTempSync('n0vel_cleanup_ambiguous_');
  addTearDown(() => root.deleteSync(recursive: true));
  _writeRelative(root, '正文/第一章 对白.md', _ambiguousBody);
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
          'manuscriptPath': '正文/第一章 对白.md',
          'annotations': [
            {
              'category': 'custom',
              'note': '第二条',
              'status': 'open',
              'quotedText': _quote,
              'startOffset': 0,
              'endOffset': _quote.length,
              'offsetReliable': true,
              'createdAtMs': 1,
              'updatedAtMs': 1,
            },
          ],
        },
      ],
    }),
  );
  return root;
}

Directory _unmatchedAnnotationRoot() {
  final root = Directory.systemTemp.createTempSync('n0vel_cleanup_unmatched_');
  addTearDown(() => root.deleteSync(recursive: true));
  const body = '开场白。\n\n收束。';
  const missingQuote = '不存在的原句';
  _writeRelative(root, '正文/第一章 缺句.md', body);
  _writeRelative(
    root,
    '作品结构.json',
    jsonEncode({
      'schemaVersion': 1,
      'files': [
        {
          'path': '正文/第一章 缺句.md',
          'role': 'manuscript',
          'entryLevel': 1,
          'order': 1,
          'volume': '',
          'chapterLabel': '第 1 章',
          'title': '第一章 缺句',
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
          'sceneTitle': '第一章 缺句',
          'chapterLabel': '第 1 章',
          'volumeTitle': '',
          'manuscriptPath': '正文/第一章 缺句.md',
          'annotations': [
            {
              'category': 'custom',
              'note': '找不到原句',
              'status': 'open',
              'quotedText': missingQuote,
              'startOffset': 0,
              'endOffset': missingQuote.length,
              'offsetReliable': true,
              'createdAtMs': 1,
              'updatedAtMs': 1,
            },
          ],
        },
      ],
    }),
  );
  return root;
}

ExternalImportPlan _previewPlan({bool withAmbiguousAnnotation = false}) {
  return ExternalImportPlan(
    bookTitle: '旧书名',
    items: [
      const ImportedDocumentItem(
        sourceName: '人物甲.md',
        content: '# 人物设定\n\n## 林默\n\n- 身份：记者',
        role: ImportedDocumentRole.characterSetting,
      ),
      const ImportedDocumentItem(
        sourceName: '人物乙.md',
        content: '# 人物设定\n\n## 林默\n\n- 身份：编辑',
        role: ImportedDocumentRole.characterSetting,
      ),
      const ImportedDocumentItem(
        sourceName: '设定表.md',
        content:
            '# 设定表\n\n| 名称 | 类型 | 详情 |\n| --- | --- | --- |\n'
            '|  | 地点 | 第一条未归类 |\n'
            '|  | 地点 | 第二条未归类 |\n'
            '|  | 地点 | 第三条未归类 |\n'
            '|  | 地点 | 第四条未归类 |',
        role: ImportedDocumentRole.worldSetting,
      ),
      if (withAmbiguousAnnotation)
        const ImportedDocumentItem(
          sourceName: '第一章 对白.md',
          content: _ambiguousBody,
          role: ImportedDocumentRole.manuscript,
          exportedChapter: ParsedChapter(
            title: '第一章 对白',
            body: _ambiguousBody,
            sourcePath: '第一章 对白.md',
          ),
        ),
    ],
    annotationScenes: withAmbiguousAnnotation
        ? const [
            ImportedSceneAnnotations(
              sceneTitle: '第一章 对白',
              chapterLabel: '第 1 章',
              manuscriptPath: '第一章 对白.md',
              annotations: [
                ImportedAnnotationRecord(
                  category: 'custom',
                  note: '第二条',
                  status: 'open',
                  quotedText: _quote,
                  startOffset: 0,
                  endOffset: _quote.length,
                  offsetReliable: true,
                  createdAtMs: 1,
                  updatedAtMs: 1,
                ),
              ],
            ),
          ]
        : const [],
  );
}

void main() {
  setUp(() {
    debugExternalImportPreviewParseCount = 0;
    AppNavigator.register(
      AppRoutes.workbench,
      (context, arguments) =>
          const Scaffold(body: Center(child: Text('工作台页面'))),
    );
  });

  testWidgets(
    '1280x720 export page keeps the primary export button visible and folds scope details',
    (tester) async {
      await _pumpImportPage(
        tester,
        seed: (registry) {
          final workspace = registry.resolve<AppWorkspaceStore>();
          workspace.createProject(projectName: '测试作品');
          workspace.createScene('第一章 开端', chapterLabel: '第 1 章');
        },
      );

      final zipButton = find.byKey(ProjectImportExportPage.exportZipButtonKey);
      expect(zipButton, findsOneWidget);
      expect(zipButton.hitTestable(), findsOneWidget);
      final rect = tester.getRect(zipButton);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(720));

      expect(
        find.byKey(ProjectImportExportPage.exportBackupScopeCardKey),
        findsOneWidget,
      );
      expect(find.text('当前作品会导出到你选择的文件夹，不会改动本机数据。'), findsOneWidget);
      expect(find.textContaining('自动备份：不会定时执行'), findsNothing);
      expect(find.textContaining('批注.json'), findsNothing);
      expect(find.textContaining('工作台记录.json'), findsNothing);
      expect(find.textContaining('作品结构.json'), findsNothing);

      await tester.tap(
        find.byKey(ProjectImportExportPage.exportBackupScopeCardKey),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('自动备份：不会定时执行'), findsOneWidget);
      expect(find.textContaining('批注.json'), findsNothing);
      expect(find.textContaining('工作台记录.json'), findsNothing);
      expect(find.textContaining('作品结构.json'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('export scope copy uses 全部章节 and text fields keep fixed labels', (
    tester,
  ) async {
    await _pumpImportPage(
      tester,
      seed: (registry) {
        final workspace = registry.resolve<AppWorkspaceStore>();
        workspace.createProject(projectName: '测试作品');
        workspace.createScene('第一章 开端', chapterLabel: '第 1 章');
      },
    );

    expect(find.textContaining('整卷'), findsNothing);
    expect(find.text('全部章节'), findsNWidgets(2));

    await tester.tap(find.text('全部章节').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('整卷'), findsNothing);
    expect(find.text('全部章节'), findsWidgets);
    expect(find.text('选定章节'), findsOneWidget);
    await tester.tap(find.text('全部章节').last);
    await tester.pumpAndSettle();

    final exportField = tester.widget<TextField>(
      find.byKey(ProjectImportExportPage.exportOutputDirectoryFieldKey),
    );
    expect(exportField.decoration?.labelText, '导出目录');
    final importField = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('external-import-path-field')),
    );
    expect(importField.decoration?.labelText, '导入路径');

    await tester.enterText(
      find.byKey(ProjectImportExportPage.exportOutputDirectoryFieldKey),
      '/tmp/output',
    );
    await tester.pump();
    expect(find.text('导出目录'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey<String>('external-import-path-field')),
      '/tmp/input',
    );
    await tester.pump();
    expect(find.text('导入路径'), findsOneWidget);
  });

  testWidgets('chapter selection chips stay inside a bounded scroll area', (
    tester,
  ) async {
    await _pumpImportPage(
      tester,
      seed: (registry) {
        final workspace = registry.resolve<AppWorkspaceStore>();
        workspace.createProject(projectName: '多章作品');
        for (var index = 1; index <= 40; index++) {
          workspace.createScene('第 $index 章 标题', chapterLabel: '第 $index 章');
        }
      },
    );

    await tester.tap(find.text('全部章节').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('选定章节').last);
    await tester.pumpAndSettle();

    final scrollBox = find.byKey(
      const ValueKey<String>('zip-chapter-chip-scroll'),
    );
    expect(scrollBox, findsOneWidget);
    expect(tester.getSize(scrollBox).height, lessThanOrEqualTo(200));
    expect(
      find.descendant(
        of: scrollBox,
        matching: find.byType(SingleChildScrollView),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('已选 0 /'), findsOneWidget);
    expect(find.byType(FilterChip), findsAtLeastNWidgets(40));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'import feedback uses one channel and cancel shows a neutral icon',
    (tester) async {
      await _pumpImportPage(tester);
      final root = _simpleManuscriptRoot();

      await _startImport(tester, '${root.path}/第一章 开端.md');
      expect(find.text('导入预览与分类确认'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();

      expect(_statusMessage(tester), '已取消导入，未导入任何内容。');
      final icon = tester.widget<Icon>(
        find.byKey(ProjectImportExportPage.statusIconKey),
      );
      expect(icon.icon, Icons.info_outline);
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
      expect(find.byIcon(Icons.info_outline_rounded), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsNothing);
      expect(find.byType(SnackBar), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey<String>('external-import-path-field')),
        '',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('external-import-preview-button')),
      );
      await tester.pump();
      expect(_statusMessage(tester), '请先选择 .zip / 文件 / 文件夹，或粘贴本地路径');
      final errorIcon = tester.widget<Icon>(
        find.byKey(ProjectImportExportPage.statusIconKey),
      );
      expect(errorIcon.icon, Icons.error_outline);
      expect(find.byType(SnackBar), findsNothing);
    },
  );

  testWidgets('successful import shows one inline status without snackbar', (
    tester,
  ) async {
    await _pumpImportPage(tester);
    final root = _simpleManuscriptRoot();

    await _startImport(tester, '${root.path}/第一章 开端.md');
    await tester.tap(
      find.byKey(const ValueKey<String>('external-import-confirm-button')),
    );
    await tester.pumpAndSettle();
    expect(find.text('工作台页面'), findsOneWidget);
    Navigator.of(tester.element(find.text('工作台页面'))).pop();
    await tester.pumpAndSettle();

    expect(_statusMessage(tester), contains('已导入《'));
    expect(find.textContaining('已导入《'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    final icon = tester.widget<Icon>(
      find.byKey(ProjectImportExportPage.statusIconKey),
    );
    expect(icon.icon, Icons.check_circle_outline);
  });

  testWidgets('format dropdown selects inline without opening a modal dialog', (
    tester,
  ) async {
    var value = StandardExportFormat.markdown;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Center(
              child: SizedBox(
                width: 280,
                child: ImportExportFormatDropdown<StandardExportFormat>(
                  title: '选择导出格式',
                  value: value,
                  items: const [
                    (StandardExportFormat.markdown, 'Markdown (.md)'),
                    (StandardExportFormat.plainText, '纯文本 (.txt)'),
                    (StandardExportFormat.html, '网页 (.html)'),
                  ],
                  onChanged: (next) => setState(() => value = next),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byType(DropdownButton<StandardExportFormat>), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<
            DropdownButton<StandardExportFormat>
          >(),
      isNotNull,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('纯文本 (.txt)'), findsOneWidget);

    await tester.tap(find.text('纯文本 (.txt)'));
    await tester.pumpAndSettle();
    expect(value, StandardExportFormat.plainText);
    expect(find.text('纯文本 (.txt)'), findsOneWidget);
    expect(find.text('Markdown (.md)'), findsNothing);
  });

  testWidgets(
    'preview dialog fits the viewport, scrolls once, toggles rows and labels next step',
    (tester) async {
      final plan = _previewPlan(withAmbiguousAnnotation: true);
      await _openPreviewDialog(tester, plan);

      final dialogRect = tester.getRect(find.byType(Dialog));
      expect(dialogRect.top, greaterThanOrEqualTo(0));
      expect(dialogRect.bottom, lessThanOrEqualTo(720));
      expect(dialogRect.height, lessThanOrEqualTo(720));
      expect(tester.takeException(), isNull);

      final dialog = find.byType(Dialog);
      expect(
        find.descendant(of: dialog, matching: find.byType(ListView)),
        findsNothing,
      );
      expect(
        find.descendant(of: dialog, matching: find.byType(Scrollbar)),
        findsOneWidget,
      );
      expect(find.text('人物甲.md'), findsOneWidget);
      expect(find.text('下一步：确认批注位置'), findsOneWidget);
      expect(find.text('确认导入并打开作品'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('external-import-confirm-button')),
        findsOneWidget,
      );

      const mergeLabel = '归并“林默”（2 份档案）';
      final semanticsHandle = tester.ensureSemantics();
      await tester.ensureVisible(find.text(mergeLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(mergeLabel));
      await tester.pump();
      final mergeCheckbox = tester.widget<Checkbox>(
        find.byKey(
          const ValueKey<String>('external-import-merge-character-林默'),
        ),
      );
      expect(mergeCheckbox.value, isTrue);
      final mergeSemantics = tester
          .getSemantics(
            find.byKey(
              const ValueKey<String>('external-import-merge-character-林默'),
            ),
          )
          .getSemanticsData();
      expect(mergeSemantics.flagsCollection.isChecked, CheckedState.isTrue);
      expect(mergeSemantics.label, mergeLabel);
      expect(mergeSemantics.hasAction(SemanticsAction.tap), isTrue);
      semanticsHandle.dispose();

      expect(find.textContaining('未归类第 4 行'), findsNothing);
      final toggle = find.byKey(
        const ValueKey<String>('external-import-toggle-unclassified-2'),
      );
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pump();
      expect(find.textContaining('未归类第 4 行'), findsOneWidget);
    },
  );

  testWidgets('preview dialog fits a smaller viewport without overflow', (
    tester,
  ) async {
    await _openPreviewDialog(
      tester,
      _previewPlan(withAmbiguousAnnotation: true),
      size: const Size(900, 560),
    );
    expect(tester.takeException(), isNull);
    final dialogRect = tester.getRect(find.byType(Dialog));
    expect(dialogRect.top, greaterThanOrEqualTo(0));
    expect(dialogRect.bottom, lessThanOrEqualTo(560));
    expect(
      find.byKey(const ValueKey<String>('external-import-confirm-button')),
      findsOneWidget,
    );
  });

  testWidgets(
    'preview dialog caches parsing on rename and invalidates when an item changes',
    (tester) async {
      final plan = _previewPlan();
      debugExternalImportPreviewParseCount = 0;
      final launch = await _openPreviewDialog(tester, plan);
      final initialParseCount = debugExternalImportPreviewParseCount;
      expect(initialParseCount, plan.items.length);
      expect(find.text('确认导入并打开作品'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('external-import-title-field')),
        '新书名一',
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey<String>('external-import-title-field')),
        '新书名二',
      );
      await tester.pump();
      expect(debugExternalImportPreviewParseCount, initialParseCount);

      await tester.tap(
        find.byKey(const ValueKey<String>('external-import-role-0')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('设定资料').last);
      await tester.pumpAndSettle();
      expect(
        debugExternalImportPreviewParseCount,
        greaterThan(initialParseCount),
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('external-import-confirm-button')),
      );
      await tester.pumpAndSettle();
      expect(launch.completed, isTrue);
      expect(launch.result?.bookTitle, '新书名二');
      expect(
        launch.result?.items.first.role,
        ImportedDocumentRole.worldSetting,
      );
    },
  );

  testWidgets(
    'placement dialog skips remaining annotations while keeping earlier choices',
    (tester) async {
      final launch = await _openPlacementDialog(tester, [
        _prompt(key: '0:0'),
        _prompt(key: '0:1', note: '不导入测试'),
      ], size: const Size(800, 560));
      expect(tester.takeException(), isNull);
      expect(find.text('其余全部跳过'), findsOneWidget);
      expect(
        find
            .byKey(
              const ValueKey<String>(
                'annotation-placement-skip-remaining-button',
              ),
            )
            .hitTestable(),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('annotation-placement-0:0-30')),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(
          const ValueKey<String>('annotation-placement-skip-remaining-button'),
        ),
      );
      await tester.pumpAndSettle();
      expect(launch.completed, isTrue);
      expect(launch.result, {'0:0': 30, '0:1': null});
    },
  );

  testWidgets(
    'partial import with unmatched annotation stays on page and offers opening imported work',
    (tester) async {
      final root = _unmatchedAnnotationRoot();
      final harness = await _pumpImportPage(tester);
      await _startImport(tester, root.path);
      expect(find.text('导入预览与分类确认'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('external-import-confirm-button')),
      );
      await tester.pumpAndSettle();

      expect(find.text('工作台页面'), findsNothing);
      expect(find.byType(ProjectImportExportPage), findsOneWidget);
      expect(_statusMessage(tester), contains('请保留原始备份。'));
      final icon = tester.widget<Icon>(
        find.byKey(ProjectImportExportPage.statusIconKey),
      );
      expect(icon.icon, Icons.error_outline);
      expect(harness.workspace.currentProjectId, isNotEmpty);
      final openButton = find.byKey(
        ProjectImportExportPage.openImportedProjectButtonKey,
      );
      expect(openButton, findsOneWidget);
      expect(
        find.descendant(of: openButton, matching: find.text('打开已导入作品')),
        findsOneWidget,
      );

      await tester.tap(openButton);
      await tester.pumpAndSettle();
      expect(find.text('工作台页面'), findsOneWidget);
    },
  );

  testWidgets(
    'placement skip-all continues import and keeps the skipped outcome visible',
    (tester) async {
      final root = _ambiguousAnnotationRoot();
      await _pumpImportPage(tester);
      await _startImport(tester, root.path);
      expect(find.text('导入预览与分类确认'), findsOneWidget);
      expect(find.text('下一步：确认批注位置'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('external-import-confirm-button')),
      );
      await tester.pumpAndSettle();
      expect(find.text('确认批注位置'), findsOneWidget);
      await tester.tap(
        find.byKey(
          const ValueKey<String>('annotation-placement-skip-remaining-button'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('工作台页面'), findsOneWidget);
      Navigator.of(tester.element(find.text('工作台页面'))).pop();
      await tester.pumpAndSettle();

      final message = _statusMessage(tester)!;
      expect(message, contains('已按你的选择跳过 1 条批注。'));
      expect(find.byIcon(Icons.error_outline), findsNothing);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    },
  );
}

import 'dart:convert';
import 'dart:io';
import 'dart:ui' show CheckedState;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/navigation/app_navigator.dart';
import 'package:novel_writer/app/state/app_draft_storage.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/import_export/data/external_document_importer.dart';
import 'package:novel_writer/features/import_export/presentation/annotation_placement_dialog.dart';
import 'package:novel_writer/features/import_export/presentation/external_import_preview_dialog.dart';
import 'package:novel_writer/features/import_export/presentation/project_import_export_page.dart';

import 'test_support/test_registry.dart';

const _quote = '知道了。';
const _ambiguousBody = '开场白。\n甲说：“知道了。”\n\n乙说：“知道了。”\n收束。';

class _PlacementLaunch {
  Map<String, int?>? result;
  bool completed = false;
}

class _PreviewLaunch {
  ExternalImportPlan? result;
  bool completed = false;
}

class _ThrowingDraftStorage extends InMemoryAppDraftStorage {
  @override
  Future<void> save(
    Map<String, Object?> data, {
    required String projectId,
  }) async {
    throw StateError('模拟磁盘写入失败');
  }
}

class _PageHarness {
  const _PageHarness({
    required this.registry,
    required this.workspace,
    required this.draft,
  });

  final ServiceRegistry registry;
  final AppWorkspaceStore workspace;
  final AppDraftStore draft;
}

Future<_PlacementLaunch> _openPlacementDialog(
  WidgetTester tester,
  List<ImportedAnnotationPlacementPrompt> prompts, {
  Size size = const Size(1400, 1000),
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

Future<_PreviewLaunch> _openPreviewDialog(
  WidgetTester tester,
  ExternalImportPlan initialPlan,
) async {
  tester.view.physicalSize = const Size(1400, 1000);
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
  String sceneTitle = '第一章 对白',
  String chapterLabel = '第 1 章',
  String volumeTitle = '第二卷 故乡',
  String note = '第二条',
  List<ImportedTextRangeCandidate> candidates = const [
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
}) => ImportedAnnotationPlacementPrompt(
  key: key,
  sceneTitle: sceneTitle,
  chapterLabel: chapterLabel,
  volumeTitle: volumeTitle,
  note: note,
  quotedText: _quote,
  candidates: candidates,
);

List<ImportedAnnotationPlacementPrompt> _longPrompts(int count) => [
  for (var index = 0; index < count; index++)
    _prompt(
      key: '0:$index',
      sceneTitle: '第 ${index + 1} 章 对白',
      chapterLabel: '第 ${index + 1} 章',
      volumeTitle: '第一卷 起点',
      note: '备注 $index',
      candidates: [
        ImportedTextRangeCandidate(
          startOffset: 100 + index * 10,
          endOffset: 104 + index * 10,
          snippet: '甲说【知道了。】$index',
        ),
        ImportedTextRangeCandidate(
          startOffset: 200 + index * 10,
          endOffset: 204 + index * 10,
          snippet: '乙说【知道了。】$index',
        ),
      ],
    ),
];

Future<_PageHarness> _pumpImportPage(
  WidgetTester tester, {
  Size size = const Size(1400, 1000),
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
  final draft = registry.resolve<AppDraftStore>();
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
  return _PageHarness(registry: registry, workspace: workspace, draft: draft);
}

void _writeRelative(Directory root, String relativePath, String content) {
  final file = File('${root.path}/$relativePath');
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}

Directory _simpleManuscriptRoot() {
  final root = Directory.systemTemp.createTempSync('n0vel_ui_simple_');
  addTearDown(() => root.deleteSync(recursive: true));
  _writeRelative(root, '第一章 开端.md', '开场文字。\n\n第二段。');
  return root;
}

Directory _ambiguousAnnotationRoot() {
  final root = Directory.systemTemp.createTempSync('n0vel_ui_ambiguous_');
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

Directory _legacyBackupRoot() {
  final root = Directory.systemTemp.createTempSync('n0vel_ui_legacy_');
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
        },
      ],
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
              'note': '第二条',
              'status': 'open',
              'quotedText': _quote,
              'startOffset': 0,
              'endOffset': _quote.length,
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
          'subScenes': [],
          'dialogueOverrides': [
            {
              'classification': 'spoken',
              'speakerName': '白鸦',
              'quotedText': _quote,
              'startOffset': 0,
              'endOffset': _quote.length,
              'updatedAtMs': 1,
            },
          ],
        },
      ],
    }),
  );
  return root;
}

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

String? _statusMessage(WidgetTester tester) => tester
    .widget<Text>(find.byKey(ProjectImportExportPage.statusMessageKey))
    .data;

ExternalImportResult _result({
  required ProjectRecord project,
  int annotationCount = 0,
  int skippedAnnotationCount = 0,
  int authorSkippedAnnotationCount = 0,
  int unmatchedAnnotationCount = 0,
  int invalidAnnotationCount = 0,
  int invalidSubSceneCount = 0,
  int invalidReviewEntryCount = 0,
  int invalidDialogueOverrideCount = 0,
  int unresolvedStructureCount = 0,
}) => ExternalImportResult(
  project: project,
  chapterCount: 2,
  characterCount: 1,
  worldNodeCount: 3,
  annotationCount: annotationCount,
  skippedAnnotationCount: skippedAnnotationCount,
  authorSkippedAnnotationCount: authorSkippedAnnotationCount,
  unmatchedAnnotationCount: unmatchedAnnotationCount,
  invalidAnnotationCount: invalidAnnotationCount,
  invalidSubSceneCount: invalidSubSceneCount,
  invalidReviewEntryCount: invalidReviewEntryCount,
  invalidDialogueOverrideCount: invalidDialogueOverrideCount,
  unresolvedStructureCount: unresolvedStructureCount,
);

String? _focusedOptionKey() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return null;
  final tile = context.findAncestorWidgetOfExactType<RadioListTile<int>>();
  final key = tile?.key;
  return key is ValueKey<String> ? key.value : null;
}

Future<void> _tabToOption(WidgetTester tester, String targetKey) async {
  for (var step = 0; step < 30; step++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    if (_focusedOptionKey() == targetKey) {
      return;
    }
  }
  fail('Could not focus option $targetKey with Tab');
}

Future<void> _tabToConfirm(WidgetTester tester) async {
  for (var step = 0; step < 30; step++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final context = FocusManager.instance.primaryFocus?.context;
    final button = context?.findAncestorWidgetOfExactType<FilledButton>();
    if (button?.key ==
        const ValueKey<String>('annotation-placement-confirm-button')) {
      return;
    }
  }
  fail('Could not focus confirm button with Tab');
}

void main() {
  setUp(() {
    AppNavigator.register(
      AppRoutes.workbench,
      (context, arguments) =>
          const Scaffold(body: Center(child: Text('工作台页面'))),
    );
  });

  testWidgets(
    'showImportedAnnotationPlacementDialog returns empty map without opening dialog when prompts is empty',
    (tester) async {
      final launch = await _openPlacementDialog(tester, const []);
      expect(launch.completed, isTrue);
      expect(launch.result, isEmpty);
      expect(find.text('确认批注位置'), findsNothing);
    },
  );

  testWidgets(
    'preview shows final character count without merge note when no duplicate names exist',
    (tester) async {
      const initialPlan = ExternalImportPlan(
        bookTitle: '无同名档案',
        items: [
          ImportedDocumentItem(
            sourceName: '人物设定.md',
            content: '# 人物设定\n\n## 林默\n\n- 身份：记者',
            role: ImportedDocumentRole.characterSetting,
          ),
        ],
      );

      await _openPreviewDialog(tester, initialPlan);

      final label = tester.widget<Text>(
        find.byKey(
          const ValueKey<String>('external-import-final-character-count'),
        ),
      );
      expect(label.data, '最终人物卡：1 张');
      expect(find.textContaining('未选择归并同名档案'), findsNothing);
    },
  );

  testWidgets('placement dialog blocks barrier and back dismissal', (
    tester,
  ) async {
    final launch = await _openPlacementDialog(tester, [
      _prompt(key: '0:0'),
      _prompt(key: '0:1', note: '不导入测试'),
    ]);
    expect(find.text('确认批注位置'), findsOneWidget);

    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.text('确认批注位置'), findsOneWidget);
    expect(launch.completed, isFalse);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('确认批注位置'), findsOneWidget);
    expect(launch.completed, isFalse);

    await tester.tap(find.text('取消本次导入'));
    await tester.pumpAndSettle();
    expect(find.text('确认批注位置'), findsNothing);
    expect(launch.completed, isTrue);
    expect(launch.result, isNull);
  });

  testWidgets(
    'placement dialog shows progress, status, highlight and radio semantics',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await _openPlacementDialog(tester, [
        _prompt(key: '0:0'),
        _prompt(key: '0:1', note: '不导入测试'),
      ]);

      final confirmFinder = find.byKey(
        const ValueKey<String>('annotation-placement-confirm-button'),
      );
      FilledButton confirmButton() =>
          tester.widget<FilledButton>(confirmFinder);
      expect(confirmButton().onPressed, isNull);
      expect(find.text('已选择 0 / 2 条，还差 2 条'), findsOneWidget);
      expect(find.text('还有 2 条批注未选择，可逐条选择，或点击“其余全部跳过”直接导入。'), findsOneWidget);
      expect(find.text('未选择'), findsNWidgets(2));
      expect(find.text('1. 第二卷 故乡 · 第一章 对白'), findsOneWidget);
      expect(find.text('备注：第二条'), findsOneWidget);
      expect(find.byType(Divider), findsNWidgets(2));

      const selectedKey = ValueKey<String>('annotation-placement-0:0-30');
      const unselectedKey = ValueKey<String>('annotation-placement-0:0-10');
      await tester.tap(find.byKey(selectedKey));
      await tester.pump();

      expect(find.text('已选择 1 / 2 条，还差 1 条'), findsOneWidget);
      expect(find.text('还有 1 条批注未选择，可逐条选择，或点击“其余全部跳过”直接导入。'), findsOneWidget);
      expect(find.text('已选第 2 处'), findsOneWidget);
      expect(find.text('未选择'), findsOneWidget);
      expect(confirmButton().onPressed, isNull);

      final selectedTile = tester.widget<RadioListTile<int>>(
        find.byKey(selectedKey),
      );
      final unselectedTile = tester.widget<RadioListTile<int>>(
        find.byKey(unselectedKey),
      );
      expect(selectedTile.selected, isTrue);
      expect(unselectedTile.selected, isFalse);

      final selectedSurface = tester.widget<Container>(
        find
            .ancestor(
              of: find.byKey(selectedKey),
              matching: find.byType(Container),
            )
            .first,
      );
      final unselectedSurface = tester.widget<Container>(
        find
            .ancestor(
              of: find.byKey(unselectedKey),
              matching: find.byType(Container),
            )
            .first,
      );
      final selectedDecoration = selectedSurface.decoration! as BoxDecoration;
      final unselectedDecoration =
          unselectedSurface.decoration! as BoxDecoration;
      expect(selectedDecoration.color, isNot(unselectedDecoration.color));
      expect(
        (selectedDecoration.border! as Border).top.width,
        greaterThan((unselectedDecoration.border! as Border).top.width),
      );

      final selectedSemantics = tester
          .getSemantics(find.byKey(selectedKey))
          .getSemanticsData()
          .flagsCollection;
      final unselectedSemantics = tester
          .getSemantics(find.byKey(unselectedKey))
          .getSemanticsData()
          .flagsCollection;
      expect(selectedSemantics.isChecked, CheckedState.isTrue);
      expect(selectedSemantics.isInMutuallyExclusiveGroup, isTrue);
      expect(unselectedSemantics.isChecked, CheckedState.isFalse);
      expect(unselectedSemantics.isInMutuallyExclusiveGroup, isTrue);

      const skipKey = ValueKey<String>('annotation-placement-0:1-skip');
      await tester.ensureVisible(find.byKey(skipKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(skipKey));
      await tester.pump();
      expect(find.text('已全部选择'), findsOneWidget);
      expect(find.text('已选择跳过'), findsOneWidget);
      expect(find.text('还有 1 条批注未选择，可逐条选择，或点击“其余全部跳过”直接导入。'), findsNothing);
      expect(confirmButton().onPressed, isNotNull);
      final skipTile = tester.widget<RadioListTile<int>>(find.byKey(skipKey));
      expect(skipTile.selected, isTrue);
      expect(
        tester
            .getSemantics(find.byKey(skipKey))
            .getSemanticsData()
            .flagsCollection
            .isChecked,
        CheckedState.isTrue,
      );
      semantics.dispose();
    },
  );

  testWidgets(
    'placement dialog scrolls a long list to the last option at 900x560',
    (tester) async {
      await _openPlacementDialog(
        tester,
        _longPrompts(8),
        size: const Size(900, 560),
      );
      expect(find.text('确认批注位置'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final scrollbar = tester.widget<Scrollbar>(find.byType(Scrollbar));
      expect(scrollbar.thumbVisibility, isTrue);
      expect(scrollbar.controller, isNotNull);

      final lastSkip = find.byKey(
        const ValueKey<String>('annotation-placement-0:7-skip'),
      );
      await tester.ensureVisible(lastSkip);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(lastSkip);
      await tester.pump();
      expect(tester.takeException(), isNull);

      final lastTile = tester.widget<RadioListTile<int>>(lastSkip);
      expect(lastTile.selected, isTrue);
      final lastStatus = tester.widget<Text>(
        find.byKey(const ValueKey<String>('annotation-placement-status-0:7')),
      );
      expect(lastStatus.data, '已选择跳过');
      expect(find.text('已选择 1 / 8 条，还差 7 条'), findsOneWidget);
    },
  );

  testWidgets('placement dialog Tab visits options in reading order', (
    tester,
  ) async {
    await _openPlacementDialog(tester, [
      _prompt(key: '0:0'),
      _prompt(key: '0:1', note: '不导入测试'),
    ]);
    final seen = <String>[];
    for (var step = 0; step < 6; step++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = _focusedOptionKey();
      expect(focused, isNotNull);
      seen.add(focused!);
    }
    expect(seen, [
      'annotation-placement-0:0-10',
      'annotation-placement-0:0-30',
      'annotation-placement-0:0-skip',
      'annotation-placement-0:1-10',
      'annotation-placement-0:1-30',
      'annotation-placement-0:1-skip',
    ]);
  });

  testWidgets('Tab focuses the last option in a scrollable long list', (
    tester,
  ) async {
    await _openPlacementDialog(
      tester,
      _longPrompts(8),
      size: const Size(900, 560),
    );
    var focusedLast = false;
    for (var step = 0; step < 24; step++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      if (_focusedOptionKey() == 'annotation-placement-0:7-skip') {
        focusedLast = true;
        break;
      }
    }
    expect(focusedLast, isTrue);
    await tester.pumpAndSettle();
    final optionRect = tester.getRect(
      find.byKey(const ValueKey<String>('annotation-placement-0:7-skip')),
    );
    final scrollRect = tester.getRect(find.byType(SingleChildScrollView));
    expect(optionRect.top, greaterThanOrEqualTo(scrollRect.top - 1));
    expect(optionRect.bottom, lessThanOrEqualTo(scrollRect.bottom + 1));
  });

  testWidgets('placement radio group arrow keys move selection and focus', (
    tester,
  ) async {
    await _openPlacementDialog(tester, [
      _prompt(key: '0:0'),
      _prompt(key: '0:1', note: '不导入测试'),
    ]);
    await _tabToOption(tester, 'annotation-placement-0:0-10');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(find.text('已选第 2 处'), findsOneWidget);
    expect(_focusedOptionKey(), 'annotation-placement-0:0-30');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(find.text('已选第 1 处'), findsOneWidget);
    expect(_focusedOptionKey(), 'annotation-placement-0:0-10');
  });

  testWidgets('placement options can be operated with Tab, Space and Enter', (
    tester,
  ) async {
    final launch = await _openPlacementDialog(tester, [
      _prompt(key: '0:0'),
      _prompt(key: '0:1', note: '不导入测试'),
    ]);

    await _tabToOption(tester, 'annotation-placement-0:0-30');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(find.text('已选择 1 / 2 条，还差 1 条'), findsOneWidget);
    expect(find.text('已选第 2 处'), findsOneWidget);

    await _tabToOption(tester, 'annotation-placement-0:1-skip');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.text('已全部选择'), findsOneWidget);
    expect(find.text('已选择跳过'), findsOneWidget);

    await _tabToConfirm(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('确认批注位置'), findsNothing);
    expect(launch.completed, isTrue);
    expect(launch.result, {'0:0': 30, '0:1': null});
  });

  testWidgets(
    'preview dialog preserves plan fields it does not edit when confirming',
    (tester) async {
      const outlineState = ImportedSceneOutlineState(
        sceneTitle: '第一章 对白',
        chapterLabel: '第 1 章',
        volumeTitle: '第一卷 故乡',
        manuscriptPath: '正文/第一章.md',
        pinnedOutlineNode: ImportedWorldNodeRef(title: '主线', type: '主线'),
        linkedWorldNodes: [ImportedWorldNodeRef(title: '故乡', type: '地点')],
      );
      const initialPlan = ExternalImportPlan(
        bookTitle: '旧作品名',
        items: [
          ImportedDocumentItem(
            sourceName: '第一章 对白.md',
            content: '正文内容。',
            role: ImportedDocumentRole.manuscript,
          ),
        ],
        unreadableFiles: ['坏文件.md'],
        sceneOutlineStates: [outlineState],
        invalidAnnotationCount: 5,
        invalidSubSceneCount: 2,
        invalidReviewEntryCount: 3,
        invalidDialogueOverrideCount: 4,
        unresolvedStructureCount: 2,
        annotationPlacementSelections: {'0:0': null},
      );

      final launch = await _openPreviewDialog(tester, initialPlan);
      expect(find.text('导入预览与分类确认'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey<String>('external-import-title-field')),
        '新作品名',
      );
      await tester.pump();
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

      expect(launch.completed, isTrue);
      final result = launch.result;
      expect(result, isNotNull);
      expect(result!.bookTitle, '新作品名');
      expect(result.items.single.role, ImportedDocumentRole.worldSetting);
      expect(result.sceneOutlineStates, same(initialPlan.sceneOutlineStates));
      expect(result.sceneOutlineStates.single.pinnedOutlineNode?.title, '主线');
      expect(
        result.sceneOutlineStates.single.linkedWorldNodes.single.title,
        '故乡',
      );
      expect(result.invalidAnnotationCount, 5);
      expect(result.invalidSubSceneCount, 2);
      expect(result.invalidReviewEntryCount, 3);
      expect(result.invalidDialogueOverrideCount, 4);
      expect(result.unresolvedStructureCount, 2);
      expect(result.unreadableFiles, ['坏文件.md']);
      expect(result.annotationPlacementSelections, {'0:0': null});
    },
  );

  testWidgets(
    'preview reports unrecoverable records, unresolved structure, and backup guidance',
    (tester) async {
      const initialPlan = ExternalImportPlan(
        bookTitle: '旧版备份',
        items: [
          ImportedDocumentItem(
            sourceName: '第一章.md',
            content: '正文内容。',
            role: ImportedDocumentRole.manuscript,
          ),
        ],
        unreadableFiles: ['/tmp/备份/批注.json'],
        invalidAnnotationCount: 1,
        invalidSubSceneCount: 2,
        invalidReviewEntryCount: 3,
        invalidDialogueOverrideCount: 1,
        unresolvedStructureCount: 1,
      );

      await _openPreviewDialog(tester, initialPlan);

      expect(
        find.byKey(const ValueKey<String>('external-import-loss-notice')),
        findsOneWidget,
      );
      expect(find.text('无法恢复：1 条批注、2 个分场、3 条审阅记录、1 条对白分类。'), findsOneWidget);
      expect(find.text('存在未解析的结构，需要手动处理。'), findsOneWidget);
      expect(find.text('有 1 个文件未能读取，未导入。'), findsOneWidget);
      expect(find.textContaining('其中的批注无法恢复。'), findsOneWidget);
      expect(find.textContaining('作品结构信息和细纲关联状态无法恢复'), findsNothing);
      expect(find.text('请保留原始备份。当前版本只读取当前备份格式，不会自动转换旧版备份。'), findsOneWidget);
    },
  );

  testWidgets(
    'legacy backup preview reports unresolved structure and unrecoverable annotations and dialogue records',
    (tester) async {
      final root = _legacyBackupRoot();
      await _pumpImportPage(tester);

      await _startImport(tester, root.path);

      expect(find.text('导入预览与分类确认'), findsOneWidget);
      expect(find.textContaining('将导入：1 章正文'), findsOneWidget);
      expect(find.text('无法恢复：1 条批注、1 条对白分类。'), findsOneWidget);
      expect(find.text('存在未解析的结构，需要手动处理。'), findsOneWidget);
      expect(find.text('有 1 个文件未能读取，未导入。'), findsNothing);
      expect(find.textContaining('未能读取文件'), findsNothing);
      expect(find.textContaining('作品结构信息和细纲关联状态无法恢复'), findsNothing);
      expect(find.text('请保留原始备份。当前版本只读取当前备份格式，不会自动转换旧版备份。'), findsOneWidget);
    },
  );

  testWidgets('preview cancel reports cancellation without modifying data', (
    tester,
  ) async {
    final root = _simpleManuscriptRoot();
    final harness = await _pumpImportPage(
      tester,
      seed: (registry) {
        final workspace = registry.resolve<AppWorkspaceStore>();
        workspace.createProject(projectName: '已有作品');
        workspace.createScene('旧章', chapterLabel: '第 1 章');
      },
    );
    final projectIdsBefore = harness.workspace.projects
        .map((project) => project.id)
        .toList();
    final sceneIdsBefore = harness.workspace.scenes
        .map((scene) => scene.id)
        .toList();
    final currentProjectBefore = harness.workspace.currentProjectId;
    final draftBefore = harness.draft.snapshot.text;

    await _startImport(tester, '${root.path}/第一章 开端.md');
    expect(find.text('导入预览与分类确认'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();

    expect(_statusMessage(tester), '已取消导入，未导入任何内容。');
    expect(find.byIcon(Icons.error_outline), findsNothing);
    expect(find.byIcon(Icons.info_outline), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(
              const ValueKey<String>('external-import-preview-button'),
            ),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      harness.workspace.projects.map((project) => project.id).toList(),
      projectIdsBefore,
    );
    expect(
      harness.workspace.scenes.map((scene) => scene.id).toList(),
      sceneIdsBefore,
    );
    expect(harness.workspace.currentProjectId, currentProjectBefore);
    expect(harness.draft.snapshot.text, draftBefore);
  });

  testWidgets(
    'placement cancel reports cancellation and preview shows annotation count',
    (tester) async {
      final root = _ambiguousAnnotationRoot();
      final harness = await _pumpImportPage(
        tester,
        seed: (registry) {
          registry.resolve<AppWorkspaceStore>().createProject(
            projectName: '已有作品',
          );
        },
      );
      final projectsBefore = harness.workspace.projects.length;
      final currentBefore = harness.workspace.currentProjectId;
      final draftBefore = harness.draft.snapshot.text;

      await _startImport(tester, root.path);
      expect(find.text('导入预览与分类确认'), findsOneWidget);
      expect(find.textContaining('· 1 条批注'), findsOneWidget);
      expect(find.text('其中 1 条批注需要下一步确认位置。'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('external-import-loss-notice')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('external-import-confirm-button')),
      );
      await tester.pumpAndSettle();
      expect(find.text('确认批注位置'), findsOneWidget);

      await tester.tap(find.text('取消本次导入'));
      await tester.pumpAndSettle();
      expect(find.text('确认批注位置'), findsNothing);
      expect(_statusMessage(tester), '已取消导入，未导入任何内容。');
      expect(find.byIcon(Icons.error_outline), findsNothing);
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(
                const ValueKey<String>('external-import-preview-button'),
              ),
            )
            .onPressed,
        isNotNull,
      );
      expect(harness.workspace.projects, hasLength(projectsBefore));
      expect(harness.workspace.currentProjectId, currentBefore);
      expect(harness.draft.snapshot.text, draftBefore);
    },
  );

  testWidgets(
    'apply persistence failure shows an error and releases the import button',
    (tester) async {
      final root = _simpleManuscriptRoot();
      await _pumpImportPage(
        tester,
        seed: (registry) {
          registry.registerFactory<AppDraftStore>(
            (r) => AppDraftStore(
              storage: _ThrowingDraftStorage(),
              workspaceStore: r.resolve<AppWorkspaceStore>(),
            ),
          );
        },
      );

      await _startImport(tester, '${root.path}/第一章 开端.md');
      expect(find.text('导入预览与分类确认'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('external-import-confirm-button')),
      );
      await tester.pumpAndSettle();

      final message = _statusMessage(tester)!;
      expect(message, contains('保存导入内容失败，部分内容可能已写入'));
      expect(message, contains('模拟磁盘写入失败'));
      expect(find.text('工作台页面'), findsNothing);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsNothing);
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(
                const ValueKey<String>('external-import-preview-button'),
              ),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'author skip during import is reported without an error and opens workbench',
    (tester) async {
      final root = _ambiguousAnnotationRoot();
      final harness = await _pumpImportPage(tester);

      await _startImport(tester, root.path);
      await tester.tap(
        find.byKey(const ValueKey<String>('external-import-confirm-button')),
      );
      await tester.pumpAndSettle();
      final skipKey = find.byKey(
        const ValueKey<String>('annotation-placement-0:0-skip'),
      );
      await tester.ensureVisible(skipKey);
      await tester.tap(skipKey);
      await tester.pump();
      await tester.tap(
        find.byKey(
          const ValueKey<String>('annotation-placement-confirm-button'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('工作台页面'), findsOneWidget);
      expect(harness.workspace.projects, hasLength(1));
      Navigator.of(tester.element(find.text('工作台页面'))).pop();
      await tester.pumpAndSettle();

      final message = _statusMessage(tester)!;
      expect(message, contains('已按你的选择跳过 1 条批注。'));
      expect(message, isNot(contains('未能')));
      expect(find.byIcon(Icons.error_outline), findsNothing);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(
                const ValueKey<String>('external-import-preview-button'),
              ),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  group('formatExternalImportOutcome', () {
    late ProjectRecord project;

    setUp(() {
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      project = registry.resolve<AppWorkspaceStore>().createProject(
        projectName: '结果作品',
      );
    });

    test('author skip alone is not an error', () {
      final outcome = formatExternalImportOutcome(
        result: _result(
          project: project,
          skippedAnnotationCount: 1,
          authorSkippedAnnotationCount: 1,
        ),
        unreadableFileCount: 0,
      );
      expect(outcome.isError, isFalse);
      expect(outcome.message, startsWith('已导入《结果作品》'));
      expect(outcome.message, contains('已按你的选择跳过 1 条批注。'));
      expect(outcome.message, isNot(contains('未能')));
    });

    test('unmatched annotations are reported as an error', () {
      final outcome = formatExternalImportOutcome(
        result: _result(
          project: project,
          skippedAnnotationCount: 2,
          unmatchedAnnotationCount: 2,
        ),
        unreadableFileCount: 0,
      );
      expect(outcome.isError, isTrue);
      expect(outcome.message, contains('有 2 条批注未能找到对应章节或原句，未导入。'));
      expect(outcome.message, isNot(contains('批注记录格式错误')));
    });

    test('invalid annotation records are reported as an error', () {
      final outcome = formatExternalImportOutcome(
        result: _result(
          project: project,
          skippedAnnotationCount: 3,
          invalidAnnotationCount: 3,
        ),
        unreadableFileCount: 0,
      );
      expect(outcome.isError, isTrue);
      expect(outcome.message, contains('有 3 条批注记录格式错误，未导入。'));
      expect(outcome.message, isNot(contains('未能找到对应章节或原句')));
    });

    test('invalid workbench records are reported as an error', () {
      final outcome = formatExternalImportOutcome(
        result: _result(
          project: project,
          invalidSubSceneCount: 2,
          invalidReviewEntryCount: 3,
          invalidDialogueOverrideCount: 1,
        ),
        unreadableFileCount: 0,
      );
      expect(outcome.isError, isTrue);
      expect(outcome.message, contains('有 2 个分场记录格式错误，未导入。'));
      expect(outcome.message, contains('有 3 条审阅记录格式错误，未导入。'));
      expect(outcome.message, contains('有 1 条对白分类格式错误，未导入。'));
      expect(outcome.message, contains('请保留原始备份。'));
    });

    test('unreadable files are reported as an error', () {
      final outcome = formatExternalImportOutcome(
        result: _result(project: project),
        unreadableFileCount: 3,
      );
      expect(outcome.isError, isTrue);
      expect(outcome.message, contains('有 3 个文件未能读取，未导入。'));
    });

    test('unresolved structure asks for manual handling', () {
      final outcome = formatExternalImportOutcome(
        result: _result(project: project, unresolvedStructureCount: 2),
        unreadableFileCount: 0,
      );
      expect(outcome.isError, isTrue);
      expect(outcome.message, contains('存在未解析的结构，需要手动处理。'));
      expect(outcome.message, isNot(contains('无法恢复')));
    });

    test('mixed outcomes keep every reason and stay an error', () {
      final outcome = formatExternalImportOutcome(
        result: _result(
          project: project,
          annotationCount: 6,
          skippedAnnotationCount: 5,
          authorSkippedAnnotationCount: 1,
          unmatchedAnnotationCount: 2,
          invalidAnnotationCount: 2,
        ),
        unreadableFileCount: 1,
      );
      expect(outcome.isError, isTrue);
      expect(outcome.message, contains('有 1 个文件未能读取，未导入。'));
      expect(outcome.message, contains('有 2 条批注未能找到对应章节或原句，未导入。'));
      expect(outcome.message, contains('有 2 条批注记录格式错误，未导入。'));
      expect(outcome.message, contains('已按你的选择跳过 1 条批注。'));
      expect(outcome.message, contains('、6 条批注'));
    });
  });
}

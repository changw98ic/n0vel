import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/state/app_draft_storage.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_version_storage.dart';
import 'package:novel_writer/app/state/app_version_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/versions/presentation/version_history_page.dart';
import 'package:novel_writer/features/workbench/editor/workbench_editor_controller.dart';
import 'package:novel_writer/features/workbench/editor/workbench_editor_models.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_command_palette.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_context_peek_bar.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_find_replace_bar.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_snapshot_drawer.dart';

Widget _subject(Widget child, {Brightness brightness = Brightness.light}) {
  return MaterialApp(
    theme: brightness == Brightness.light ? AppTheme.light() : AppTheme.dark(),
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets('palette filters across fields and wraps keyboard selection', (
    tester,
  ) async {
    final selected = <String>[];
    final actions = [
      WorkbenchPaletteAction(
        id: 'scene',
        title: 'Bridge Scene',
        subtitle: '第 2 章',
        group: '章节跳转',
        icon: Icons.article_outlined,
        onSelect: () => selected.add('scene'),
      ),
      WorkbenchPaletteAction(
        id: 'manual',
        title: 'Save Snapshot',
        subtitle: 'Manual checkpoint',
        group: '版本与工具',
        shortcutHint: '⌘S',
        icon: Icons.save_outlined,
        onSelect: () => selected.add('manual'),
      ),
      WorkbenchPaletteAction(
        id: 'history',
        title: 'Snapshot History',
        subtitle: 'Review checkpoints',
        group: '版本与工具',
        icon: Icons.history,
        onSelect: () => selected.add('history'),
      ),
    ];
    await tester.pumpWidget(
      _subject(
        Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showWorkbenchCommandPalette(
                context: context,
                actions: actions,
              ),
              child: const Text('打开命令面板'),
            ),
          ),
        ),
      ),
    );

    Future<void> openPalette() async {
      await tester.tap(find.text('打开命令面板'));
      await tester.pumpAndSettle();
    }

    await openPalette();
    expect(find.text('章节跳转'), findsOneWidget);
    expect(find.text('版本与工具'), findsOneWidget);
    expect(find.text('⌘S'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '工具 SHOT  check');
    await tester.pumpAndSettle();
    expect(find.text('Bridge Scene'), findsNothing);
    expect(find.text('Save Snapshot'), findsOneWidget);
    expect(find.text('Snapshot History'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ListTile>(find.widgetWithText(ListTile, 'Snapshot History'))
          .selected,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ListTile>(find.widgetWithText(ListTile, 'Save Snapshot'))
          .selected,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(selected, ['history']);
    expect(find.byType(WorkbenchCommandPalette), findsNothing);

    await openPalette();
    await tester.enterText(find.byType(TextField), 'absent');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的命令'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(WorkbenchCommandPalette), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(selected, ['history']);
    expect(find.byType(WorkbenchCommandPalette), findsNothing);
  });

  test('search ranges are literal and use editor text offsets', () {
    const text = '𠮷 a.b A.B ab';
    final matches = findMatchesInText(text, 'a.b');
    expect(matches, [
      const TextRange(start: 3, end: 6),
      const TextRange(start: 7, end: 10),
    ]);
    expect(findMatchesInText(text, ''), isEmpty);
    expect(
      findMatchesInText(text, 'a.b', caseSensitive: true),
      matches.take(1),
    );

    final spans = buildSearchDecorationSpans(
      matches,
      1,
      AppTheme.light().colorScheme,
    );
    expect(
      spans.map((span) => span.layer),
      everyElement(DecorationLayer.searchHit),
    );
    expect(spans.map((span) => (span.start, span.end)), [(3, 6), (7, 10)]);
    expect(
      spans.first.style.backgroundColor,
      isNot(spans.last.style.backgroundColor),
    );
  });

  testWidgets('find navigates and replaces after saving recovery snapshot', (
    tester,
  ) async {
    final editor = WorkbenchTextEditingController(text: 'one ONE one');
    addTearDown(editor.dispose);
    final saved = Completer<void>();
    final beforeReplace = <String>[];
    final activeMatches = <TextRange>[];
    var decorations = <TextDecorationSpan>[];
    var closed = false;
    await tester.pumpWidget(
      _subject(
        Align(
          alignment: Alignment.topRight,
          child: WorkbenchFindReplaceBar(
            controller: editor,
            onClose: () => closed = true,
            onActiveMatchChanged: activeMatches.add,
            onDecorationsChanged: (spans) {
              decorations = spans;
              editor.setLayerDecorations(DecorationLayer.searchHit, spans);
            },
            onBeforeReplaceAll: () {
              beforeReplace.add(editor.text);
              return saved.future;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('0 / 0'), findsOneWidget);
    final query = find.byType(TextField);
    await tester.enterText(query, 'one');
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);
    expect(decorations, hasLength(3));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(find.text('3 / 3'), findsOneWidget);
    expect(activeMatches.last, const TextRange(start: 8, end: 11));

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);

    await tester.tap(find.byTooltip('区分大小写'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.byTooltip('区分大小写'));
    await tester.tap(find.byTooltip('显示替换'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'two');
    await tester.tap(find.text('替换当前'));
    await tester.pumpAndSettle();
    expect(editor.text, 'two ONE one');
    expect(find.text('1 / 2'), findsOneWidget);
    expect(activeMatches.last, const TextRange(start: 4, end: 7));
    expect(beforeReplace, isEmpty);

    await tester.tap(find.text('全部替换'));
    await tester.pump();
    expect(beforeReplace, ['two ONE one']);
    expect(editor.text, 'two ONE one');
    saved.complete();
    await tester.pumpAndSettle();
    expect(editor.text, 'two two two');
    expect(find.text('0 / 0'), findsOneWidget);
    expect(decorations, isEmpty);

    await tester.enterText(find.byType(TextField).first, 'two');
    await tester.pumpAndSettle();
    expect(decorations, hasLength(3));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(decorations, isEmpty);
  });

  testWidgets('replace all leaves the draft intact if the snapshot fails', (
    tester,
  ) async {
    final editor = TextEditingController(text: '前文 后文');
    addTearDown(editor.dispose);
    await tester.pumpWidget(
      _subject(
        WorkbenchFindReplaceBar(
          controller: editor,
          showReplace: true,
          onClose: () {},
          onBeforeReplaceAll: () async => throw StateError('测试写入失败'),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, '文');
    await tester.enterText(find.byType(TextField).last, '句');
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部替换'));
    await tester.pumpAndSettle();
    expect(editor.text, '前文 后文');
    expect(find.textContaining('保存恢复点失败'), findsOneWidget);
  });

  testWidgets('replace all preserves edits made while saving the snapshot', (
    tester,
  ) async {
    final editor = TextEditingController(text: '前文 后文');
    addTearDown(editor.dispose);
    final saved = Completer<void>();
    await tester.pumpWidget(
      _subject(
        WorkbenchFindReplaceBar(
          controller: editor,
          showReplace: true,
          onClose: () {},
          onBeforeReplaceAll: () => saved.future,
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, '文');
    await tester.enterText(find.byType(TextField).last, '句');
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部替换'));
    await tester.pump();

    editor.text = '新增 前文 后文';
    saved.complete();
    await tester.pumpAndSettle();
    expect(editor.text, '新增 前文 后文');
    expect(find.textContaining('正文或查找条件已变化'), findsOneWidget);

    await tester.tap(find.text('全部替换'));
    await tester.pumpAndSettle();
    expect(editor.text, '新增 前句 后句');
  });

  testWidgets('closing find returns focus and editor can undo replacement', (
    tester,
  ) async {
    final editor = WorkbenchTextEditingController(text: '旧词 旧词');
    final editorFocus = FocusNode();
    final undo = UndoHistoryController();
    addTearDown(editor.dispose);
    addTearDown(editorFocus.dispose);
    addTearDown(undo.dispose);
    var showFind = false;
    await tester.pumpWidget(
      _subject(
        StatefulBuilder(
          builder: (context, setState) => Stack(
            fit: StackFit.expand,
            children: [
              TextField(
                controller: editor,
                focusNode: editorFocus,
                undoController: undo,
                autofocus: true,
              ),
              Positioned(
                bottom: 0,
                child: TextButton(
                  onPressed: () => setState(() => showFind = true),
                  child: const Text('打开查找'),
                ),
              ),
              if (showFind)
                Positioned(
                  top: 0,
                  right: 0,
                  child: WorkbenchFindReplaceBar(
                    controller: editor,
                    showReplace: true,
                    onClose: () {
                      setState(() => showFind = false);
                      editorFocus.requestFocus();
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开查找'));
    await tester.pumpAndSettle();
    final inputs = find.descendant(
      of: find.byType(WorkbenchFindReplaceBar),
      matching: find.byType(TextField),
    );
    await tester.enterText(inputs.first, '旧词');
    await tester.enterText(inputs.last, '新词');
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部替换'));
    await tester.pumpAndSettle();
    expect(editor.text, '新词 新词');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(WorkbenchFindReplaceBar), findsNothing);
    expect(editorFocus.hasFocus, isTrue);
    undo.undo();
    await tester.pumpAndSettle();
    expect(editor.text, '旧词 旧词');
  });

  testWidgets('version history compares and restores a single saved snapshot', (
    tester,
  ) async {
    final versionStorage = InMemoryAppVersionStorage();
    final versionStore = AppVersionStore(storage: versionStorage);
    final draftStore = AppDraftStore(storage: InMemoryAppDraftStorage());
    final registry = ServiceRegistry()
      ..registerSingleton<AppSettingsStore>(
        AppSettingsStore(storage: InMemoryAppSettingsStorage()),
      )
      ..registerSingleton<AppVersionStore>(versionStore)
      ..registerSingleton<AppDraftStore>(draftStore);
    addTearDown(registry.disposeAll);
    versionStore.importJson({
      'entries': [
        const VersionEntry(
          label: '第一稿',
          content: '旧词',
          kind: VersionSnapshotKind.manual,
        ).toJson(),
      ],
    });
    draftStore.updateText('新句子。');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [serviceRegistryProvider.overrideWithValue(registry)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const VersionHistoryPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('早期快照'), findsOneWidget);
    expect(find.text('手动'), findsOneWidget);
    expect(find.text('2 字'), findsOneWidget);
    expect(find.widgetWithText(SelectableText, '旧词'), findsOneWidget);
    expect(find.text('恢复前会自动保存当前草稿的保护快照'), findsOneWidget);
    final restoreButton = find.widgetWithText(FilledButton, '恢复此版本');
    expect(tester.widget<FilledButton>(restoreButton).onPressed, isNotNull);

    await tester.tap(find.text('对比当前正文'));
    await tester.pumpAndSettle();
    expect(find.text('有效字数变化 +1 字'), findsOneWidget);
    await tester.tap(restoreButton.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('确定要恢复到此版本吗？当前草稿内容会被替换。'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '恢复'));
    await tester.pumpAndSettle();
    expect(draftStore.snapshot.text, '旧词');
    expect(versionStore.entries, hasLength(2));
    final protected = versionStore.entries.first;
    expect(protected.kind, VersionSnapshotKind.restore);
    expect(protected.content, '新句子。');
    final saved = await versionStorage.load(
      projectId: versionStore.activeProjectId,
    );
    expect((saved!['entries'] as List).first, protected.toJson());
    expect(tester.widget<FilledButton>(restoreButton).onPressed, isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'snapshot drawer shows metadata and restores through ${brightness.name} diff',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 840));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final timestamp = DateTime(2025, 1, 2, 3, 4).millisecondsSinceEpoch;
        final entries = [
          VersionEntry(
            label: '第一稿',
            content: '旧词',
            kind: VersionSnapshotKind.manual,
            createdAtMs: timestamp,
          ),
          const VersionEntry(label: '早期记录', content: '首稿。'),
          const VersionEntry(
            label: '改前',
            content: '原稿。',
            kind: VersionSnapshotKind.preAiBatch,
          ),
          const VersionEntry(
            label: '改后',
            content: '修订。',
            kind: VersionSnapshotKind.aiCommit,
          ),
          const VersionEntry(
            label: '保护',
            content: '现稿。',
            kind: VersionSnapshotKind.restore,
          ),
        ];
        final restored = <VersionEntry>[];
        var saveCount = 0;
        var closed = false;
        await tester.pumpWidget(
          _subject(
            Align(
              alignment: Alignment.centerRight,
              child: WorkbenchSnapshotDrawer(
                entries: entries,
                currentText: '新句子。',
                onSaveSnapshot: () => saveCount++,
                onRestoreSnapshot: restored.add,
                onClose: () => closed = true,
              ),
            ),
            brightness: brightness,
          ),
        );
        expect(find.text('版本恢复点'), findsOneWidget);
        expect(find.text('2025-01-02 03:04'), findsOneWidget);
        expect(find.text('早期快照'), findsNWidgets(4));
        for (final label in ['手动', '自动', 'AI 改前', 'AI 采纳', '恢复前保护']) {
          expect(find.text(label), findsOneWidget);
        }
        expect(find.text('2 字'), findsNWidgets(5));
        await tester.tap(find.text('立即保存快照'));
        expect(saveCount, 1);

        await tester.tap(find.text('对比 Diff').first);
        await tester.pumpAndSettle();
        expect(find.text('版本对比'), findsOneWidget);
        expect(find.text('有效字数变化 +1 字'), findsOneWidget);
        final diff = tester.widget<SelectableText>(find.byType(SelectableText));
        final spans = diff.textSpan!.children!.cast<TextSpan>();
        final deletion = spans.firstWhere((span) => span.text == '旧词');
        final insertion = spans.firstWhere((span) => span.text == '新句子。');
        expect(deletion.style?.decoration, TextDecoration.lineThrough);
        expect(insertion.style?.fontWeight, FontWeight.w600);
        expect(
          deletion.style?.backgroundColor,
          isNot(insertion.style?.backgroundColor),
        );
        for (final change in [deletion, insertion]) {
          final foreground = change.style!.color!.computeLuminance() + 0.05;
          final background =
              change.style!.backgroundColor!.computeLuminance() + 0.05;
          final contrast = brightness == Brightness.dark
              ? foreground / background
              : background / foreground;
          expect(contrast, greaterThanOrEqualTo(4.5));
        }

        await tester.tap(find.text('恢复此版本'));
        await tester.pumpAndSettle();
        expect(restored, [entries.first]);
        expect(find.text('版本对比'), findsNothing);
        await tester.tap(find.text('恢复').at(1));
        expect(restored, [entries.first, entries[1]]);
        await tester.tap(find.byTooltip('关闭版本恢复点'));
        expect(closed, isTrue);
      },
    );
  }

  testWidgets(
    'context peek opens from either pill and collapses on click or Esc',
    (tester) async {
      final tail = '${'甲' * 299}👩‍💻';
      const goal = '找到线索';
      const beat = '调查旧桥';
      await tester.pumpWidget(
        _subject(
          Align(
            alignment: Alignment.topCenter,
            child: WorkbenchContextPeekBar(
              previousSceneTail: '被截掉的开头$tail',
              sceneGoal: goal,
              beatSummaries: const [beat],
            ),
          ),
        ),
      );

      expect(find.byType(SelectableText), findsNothing);
      await tester.tap(find.text('接续上文'));
      await tester.pumpAndSettle();
      expect(find.text(tail), findsOneWidget);

      await tester.tap(find.text('本场目标'));
      await tester.pumpAndSettle();
      expect(find.text(tail), findsNothing);
      expect(find.text('$goal\n• $beat'), findsOneWidget);

      await tester.tap(find.text('本场目标'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsNothing);
      await tester.tap(find.text('接续上文'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsNothing);
    },
  );
}

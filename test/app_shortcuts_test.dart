import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/keyboard/app_shortcuts.dart';

void main() {
  group('WorkbenchShortcutActions', () {
    late List<String> actions;
    const desktopPlatforms = TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    });

    setUp(() {
      actions = <String>[];
    });

    Widget buildSubject({
      TextEditingController? editor,
      bool useChapterDrawerCallback = true,
    }) {
      return MaterialApp(
        home: WorkbenchShortcutActions(
          onSaveVersion: () => actions.add('saveVersion'),
          onToggleMenuDrawer: () => actions.add('toggleMenuDrawer'),
          onToggleResourcesPanel: () => actions.add('toggleResourcesPanel'),
          onToggleAiPanel: () => actions.add('toggleAiPanel'),
          onToggleSettingsPanel: () => actions.add('toggleSettingsPanel'),
          onOpenReadingMode: () => actions.add('openReadingMode'),
          onCreateScene: () => actions.add('createScene'),
          onCloseActivePanel: () => actions.add('closeActivePanel'),
          onSelectPreviousScene: () => actions.add('selectPreviousScene'),
          onSelectNextScene: () => actions.add('selectNextScene'),
          onOpenCommandPalette: () => actions.add('openCommandPalette'),
          onToggleChapterDrawer: useChapterDrawerCallback
              ? () => actions.add('toggleChapterDrawer')
              : null,
          onToggleDeepFocus: () => actions.add('toggleDeepFocus'),
          onFindInChapter: () => actions.add('findInChapter'),
          onReplaceInChapter: () => actions.add('replaceInChapter'),
          onOpenVersionHistory: () => actions.add('openVersionHistory'),
          child: editor == null
              ? const Focus(
                  autofocus: true,
                  child: Scaffold(body: SizedBox.expand()),
                )
              : Scaffold(
                  body: TextField(
                    controller: editor,
                    autofocus: true,
                    maxLines: null,
                  ),
                ),
        ),
      );
    }

    Future<void> sendShortcut(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool meta = false,
      bool control = false,
      bool shift = false,
      bool alt = false,
    }) async {
      final modifiers = [
        if (meta) LogicalKeyboardKey.metaLeft,
        if (control) LogicalKeyboardKey.controlLeft,
        if (shift) LogicalKeyboardKey.shiftLeft,
        if (alt) LogicalKeyboardKey.altLeft,
      ];
      for (final modifier in modifiers) {
        await tester.sendKeyDownEvent(modifier);
      }
      await tester.sendKeyEvent(key);
      for (final modifier in modifiers.reversed) {
        await tester.sendKeyUpEvent(modifier);
      }
      await tester.pump();
    }

    testWidgets(
      'uses the platform modifier for standard workbench actions',
      (tester) async {
        await tester.pumpWidget(buildSubject());
        await tester.pumpAndSettle();
        final mac = defaultTargetPlatform == TargetPlatform.macOS;
        const shortcuts = [
          (LogicalKeyboardKey.keyS, false, false, 'saveVersion'),
          (LogicalKeyboardKey.backslash, false, false, 'toggleChapterDrawer'),
          (LogicalKeyboardKey.keyP, true, false, 'toggleResourcesPanel'),
          (LogicalKeyboardKey.keyA, true, false, 'toggleAiPanel'),
          (LogicalKeyboardKey.comma, true, false, 'toggleSettingsPanel'),
          (LogicalKeyboardKey.keyR, true, false, 'openReadingMode'),
          (LogicalKeyboardKey.keyN, false, false, 'createScene'),
          (LogicalKeyboardKey.arrowUp, false, true, 'selectPreviousScene'),
          (LogicalKeyboardKey.arrowDown, false, true, 'selectNextScene'),
        ];
        await sendShortcut(
          tester,
          LogicalKeyboardKey.keyM,
          meta: mac,
          control: !mac,
        );
        expect(actions, isEmpty);
        for (final (key, shift, alt, action) in shortcuts) {
          actions.clear();
          await sendShortcut(
            tester,
            key,
            meta: mac,
            control: !mac,
            shift: shift,
            alt: alt,
          );
          expect(actions, [action]);
        }
      },
      variant: desktopPlatforms,
    );

    testWidgets('backslash reaches the original drawer callback when needed', (
      tester,
    ) async {
      await tester.pumpWidget(buildSubject(useChapterDrawerCallback: false));
      await tester.pumpAndSettle();
      await sendShortcut(tester, LogicalKeyboardKey.backslash, control: true);
      expect(actions, ['toggleMenuDrawer']);
    });

    test('workbenchShortcutMap contains all expected shortcut entries', () {
      expect(workbenchShortcutMap, isNotEmpty);
      final intents = workbenchShortcutMap.values.toList();
      expect(intents.whereType<SaveVersionIntent>(), hasLength(2));
      expect(intents.whereType<ToggleChapterDrawerIntent>(), hasLength(2));
      expect(intents.whereType<OpenCommandPaletteIntent>(), hasLength(2));
      expect(intents.whereType<ToggleDeepFocusIntent>(), hasLength(2));
      expect(intents.whereType<FindInChapterIntent>(), hasLength(2));
      expect(intents.whereType<ReplaceInChapterIntent>(), hasLength(3));
      expect(intents.whereType<OpenVersionHistoryIntent>(), hasLength(2));
      expect(intents.whereType<ToggleResourcesPanelIntent>(), hasLength(2));
      expect(intents.whereType<ToggleAiPanelIntent>(), hasLength(2));
      expect(intents.whereType<ToggleSettingsPanelIntent>(), hasLength(2));
      expect(intents.whereType<OpenReadingModeIntent>(), hasLength(2));
      expect(intents.whereType<CreateSceneIntent>(), hasLength(2));
      expect(intents.whereType<CloseActivePanelIntent>(), hasLength(1));
      expect(intents.whereType<SelectPreviousSceneIntent>(), hasLength(2));
      expect(intents.whereType<SelectNextSceneIntent>(), hasLength(2));
    });

    testWidgets(
      'dispatches shortcuts with a focused editor and preserves selection',
      (tester) async {
        final editor = TextEditingController();
        addTearDown(editor.dispose);
        await tester.pumpWidget(buildSubject(editor: editor));
        await tester.pumpAndSettle();
        final field = find.byType(TextField);
        await tester.enterText(field, '第一行\nsecond line');
        expect(editor.text, '第一行\nsecond line');
        expect(await tester.sendKeyEvent(LogicalKeyboardKey.keyX), isFalse);

        final mac = defaultTargetPlatform == TargetPlatform.macOS;
        if (mac) {
          editor.selection = const TextSelection.collapsed(offset: 5);
          await sendShortcut(tester, LogicalKeyboardKey.keyF, control: true);
          expect(editor.selection, const TextSelection.collapsed(offset: 6));
          expect(actions, isEmpty);
          editor.selection = const TextSelection.collapsed(offset: 15);
        }
        await sendShortcut(tester, LogicalKeyboardKey.arrowLeft, shift: true);
        expect(
          editor.selection,
          const TextSelection(baseOffset: 15, extentOffset: 14),
        );
        await sendShortcut(
          tester,
          LogicalKeyboardKey.arrowUp,
          meta: mac,
          control: !mac,
          shift: true,
        );
        expect(editor.selection.extentOffset, lessThan(14));
        expect(actions, isEmpty);
        final selection = editor.selection;

        await sendShortcut(
          tester,
          LogicalKeyboardKey.keyK,
          meta: mac,
          control: !mac,
        );
        await sendShortcut(
          tester,
          LogicalKeyboardKey.keyF,
          meta: mac,
          control: !mac,
        );
        await sendShortcut(
          tester,
          LogicalKeyboardKey.keyF,
          meta: mac,
          control: !mac,
          shift: true,
        );
        await sendShortcut(
          tester,
          LogicalKeyboardKey.keyH,
          meta: mac,
          control: !mac,
        );
        if (mac) {
          await sendShortcut(
            tester,
            LogicalKeyboardKey.keyF,
            meta: true,
            alt: true,
          );
        }
        await sendShortcut(
          tester,
          LogicalKeyboardKey.keyH,
          meta: mac,
          control: !mac,
          shift: true,
        );
        await sendShortcut(
          tester,
          LogicalKeyboardKey.arrowDown,
          meta: mac,
          control: !mac,
          alt: true,
        );
        await sendShortcut(tester, LogicalKeyboardKey.escape);
        expect(actions, [
          'openCommandPalette',
          'findInChapter',
          'toggleDeepFocus',
          'replaceInChapter',
          if (mac) 'replaceInChapter',
          'openVersionHistory',
          'selectNextScene',
          'closeActivePanel',
        ]);
        expect(editor.selection, selection);
      },
      variant: desktopPlatforms,
    );
  });
}

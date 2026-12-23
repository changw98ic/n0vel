import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/desktop_shell.dart';
import 'package:novel_writer/features/characters/presentation/character_library_components.dart';
import 'package:novel_writer/features/characters/presentation/character_library_page.dart';

import 'test_support/test_registry.dart';

Future<AppWorkspaceStore> _pumpCharacterLibrary(
  WidgetTester tester, {
  void Function(AppWorkspaceStore workspace)? setup,
  CharacterLibraryUiState uiState = CharacterLibraryUiState.ready,
}) async {
  await tester.binding.setSurfaceSize(const Size(1440, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final registry = createTestRegistry();
  addTearDown(registry.disposeAll);
  final workspace = registry.resolve<AppWorkspaceStore>();
  workspace.createProject(projectName: '人物库测试');
  setup?.call(workspace);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [serviceRegistryProvider.overrideWithValue(registry)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: CharacterLibraryPage(uiState: uiState),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return workspace;
}

void main() {
  testWidgets('搜索无结果时保留输入框并支持继续输入与退格', (tester) async {
    await _pumpCharacterLibrary(
      tester,
      setup: (workspace) {
        workspace.createCharacter(name: '柳溪', role: '调查记者');
      },
    );

    final searchField = find.byKey(CharacterLibraryPage.searchFieldKey);
    expect(searchField, findsOneWidget);

    await tester.enterText(searchField, '柳溪x');
    await tester.pump();

    expect(find.text('没有找到匹配角色'), findsOneWidget);
    expect(find.text('清空搜索'), findsOneWidget);
    expect(find.byType(CharacterListButton), findsNothing);
    expect(searchField, findsOneWidget);

    await tester.tap(searchField);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();

    expect(searchField, findsOneWidget);
    expect(tester.widget<TextField>(searchField).controller?.text, '柳溪');
    final buttons = tester
        .widgetList<CharacterListButton>(find.byType(CharacterListButton))
        .map((button) => button.label)
        .toList();
    expect(buttons, ['柳溪']);
  });

  testWidgets('顶栏统一、纸面面板且不显示静态已保存底栏', (tester) async {
    await _pumpCharacterLibrary(
      tester,
      setup: (workspace) {
        workspace.createCharacter(name: '柳溪');
      },
    );

    final header = tester.widget<DesktopHeaderBar>(
      find.byType(DesktopHeaderBar),
    );
    expect(header.tabs, ['书架', '作品资料', '编辑']);
    expect(header.activeTabIndex, 1);

    final shell = tester.widget<DesktopShellFrame>(
      find.byType(DesktopShellFrame),
    );
    expect(shell.statusBar, isNull);
    expect(find.byType(BottomSpecBar), findsNothing);
    expect(find.textContaining('已保存'), findsNothing);

    for (final panelKey in [
      CharacterLibraryPage.sidebarPanelKey,
      CharacterLibraryPage.detailPanelKey,
    ]) {
      final panel = find.byKey(panelKey);
      expect(panel, findsOneWidget);
      final container = tester.widget<Container>(panel);
      expect(container.decoration, appPanelDecoration(tester.element(panel)));
      expect(
        find.descendant(of: panel, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
    }
  });

  testWidgets('新书无角色时保留创建第一个角色引导且搜索框可见', (tester) async {
    await _pumpCharacterLibrary(tester);

    expect(find.text('创建第一个角色'), findsOneWidget);
    expect(find.byKey(CharacterLibraryPage.searchFieldKey), findsOneWidget);
  });

  testWidgets('删除被引用角色使用模态对话框并展示真实关联场景列表', (tester) async {
    late AppWorkspaceStore workspace;
    late CharacterRecord character;
    late List<SceneRecord> linkedScenes;
    await _pumpCharacterLibrary(
      tester,
      setup: (ws) {
        workspace = ws;
        ws.createScene('雨夜码头');
        ws.createScene('码头对峙');
        linkedScenes = ws.scenes
            .where((scene) => scene.title == '雨夜码头' || scene.title == '码头对峙')
            .toList();
        expect(linkedScenes.length, 2);
        character = ws.createCharacter(name: '柳溪', role: '调查记者');
        for (final scene in linkedScenes) {
          ws.setCharacterSceneLinked(
            characterId: character.id,
            sceneId: scene.id,
            linked: true,
          );
        }
      },
    );

    await tester.tap(find.byKey(CharacterLibraryPage.deleteButtonKey));
    await tester.pumpAndSettle();

    final dialog = find.byType(DesktopModalDialog);
    expect(dialog, findsOneWidget);
    expect(find.text('删除被引用角色？'), findsOneWidget);
    for (final scene in linkedScenes) {
      expect(
        find.descendant(of: dialog, matching: find.text(scene.displayLocation)),
        findsOneWidget,
      );
    }

    final confirmFinder = find.descendant(
      of: dialog,
      matching: find.widgetWithText(FilledButton, '确认删除'),
    );
    expect(confirmFinder, findsOneWidget);
    final confirmButton = tester.widget<FilledButton>(confirmFinder);
    final confirmColor = confirmButton.style?.backgroundColor?.resolve(
      <WidgetState>{},
    );
    expect(confirmColor, appDangerColor);

    await tester.tap(find.descendant(of: dialog, matching: find.text('取消')));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopModalDialog), findsNothing);
    expect(workspace.characters.any((c) => c.id == character.id), isTrue);

    await tester.tap(find.byKey(CharacterLibraryPage.deleteButtonKey));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(DesktopModalDialog),
        matching: find.text('确认删除'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DesktopModalDialog), findsNothing);
    expect(workspace.characters, isEmpty);
  });

  testWidgets('长章节列表只展示已关联场景并可搜索添加和移除', (tester) async {
    late AppWorkspaceStore workspace;
    late List<SceneRecord> scenes;
    await _pumpCharacterLibrary(
      tester,
      setup: (ws) {
        workspace = ws;
        for (var i = 0; i < 60; i++) {
          ws.createScene(
            '章节场景 $i',
            matchOutline: false,
            pinMatchedOutline: false,
            reusePlaceholder: false,
          );
        }
        scenes = ws.scenes;
        final character = ws.createCharacter(name: '柳溪', role: '调查记者');
        ws.setCharacterSceneLinked(
          characterId: character.id,
          sceneId: scenes.first.id,
          linked: true,
        );
      },
    );

    expect(find.byType(FilterChip), findsNothing);
    expect(find.byType(InputChip), findsOneWidget);
    expect(find.text(scenes.first.displayLocation), findsOneWidget);
    for (final scene in scenes.skip(1)) {
      expect(find.text(scene.displayLocation), findsNothing);
    }

    await tester.tap(find.byKey(CharacterLibraryPage.addLinkedSceneButtonKey));
    await tester.pumpAndSettle();

    final dialog = find.byType(DesktopModalDialog);
    expect(dialog, findsOneWidget);
    expect(
      find.byKey(CharacterSceneLinkPickerDialog.searchFieldKey),
      findsOneWidget,
    );
    final visibleTiles = find.byType(CheckboxListTile).evaluate().length;
    expect(visibleTiles, greaterThan(0));
    expect(visibleTiles, lessThan(scenes.length));

    final target = scenes[10];
    await tester.enterText(
      find.byKey(CharacterSceneLinkPickerDialog.searchFieldKey),
      target.displayLocation,
    );
    await tester.pumpAndSettle();
    final option = find.byType(CheckboxListTile);
    expect(option, findsOneWidget);
    await tester.tap(option);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: dialog, matching: find.text('确定')));
    await tester.pumpAndSettle();

    expect(find.byType(InputChip), findsNWidgets(2));
    expect(
      workspace.characters.single.linkedSceneIds,
      containsAll([scenes.first.id, target.id]),
    );

    await tester.tap(find.byTooltip('移除关联').first);
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsOneWidget);
    expect(workspace.characters.single.linkedSceneIds.length, 1);
  });
}

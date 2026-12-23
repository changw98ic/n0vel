import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/app_list_filter.dart';
import 'package:novel_writer/app/widgets/desktop_shell.dart';
import 'package:novel_writer/features/worldbuilding/presentation/worldbuilding_page.dart';

import 'test_support/test_registry.dart';
import 'test_support/workspace_seed.dart';

const _nodeId = 'world-old-port-rule';
const _ruleFieldKey = ValueKey<String>(
  'worldbuilding-rule-field-world-old-port-rule',
);

String _fieldText(WidgetTester tester, Key key) {
  final editable = tester.widget<EditableText>(
    find.descendant(of: find.byKey(key), matching: find.byType(EditableText)),
  );
  return editable.controller.text;
}

Future<AppWorkspaceStore> _pumpWorldbuilding(
  WidgetTester tester, {
  WorldbuildingUiState uiState = WorldbuildingUiState.ready,
  void Function(AppWorkspaceStore workspace)? seed,
}) async {
  await tester.binding.setSurfaceSize(const Size(1280, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final registry = createTestRegistry();
  addTearDown(registry.disposeAll);
  registry.registerFactory<AppWorkspaceStore>(
    (_) => AppWorkspaceStore(storage: seededWorkspaceStorage()),
  );
  final workspace = registry.resolve<AppWorkspaceStore>();
  seed?.call(workspace);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [serviceRegistryProvider.overrideWithValue(registry)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: WorldbuildingPage(uiState: uiState),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return workspace;
}

void main() {
  testWidgets('新增规则立即显示并连续追加，手动输入不会被 store 回写覆盖', (tester) async {
    final workspace = await _pumpWorldbuilding(tester);

    expect(_fieldText(tester, _ruleFieldKey), isEmpty);
    final addRuleButton = find.byKey(WorldbuildingPage.addRuleButtonKey);
    expect(
      find.descendant(
        of: find.byKey(WorldbuildingPage.rulesPanelKey),
        matching: addRuleButton,
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(DesktopHeaderBar),
        matching: find.text('新增规则'),
      ),
      findsNothing,
    );

    await tester.tap(addRuleButton);
    await tester.pump();
    expect(_fieldText(tester, _ruleFieldKey), '新增规则：');
    expect(workspace.worldNodes.single.ruleSummary, '新增规则：');

    await tester.tap(addRuleButton);
    await tester.pump();
    expect(_fieldText(tester, _ruleFieldKey), '新增规则：\n新增规则：');
    expect(workspace.worldNodes.single.ruleSummary, '新增规则：\n新增规则：');

    await tester.enterText(find.byKey(_ruleFieldKey), ' 手写规则 ');
    await tester.pump();
    expect(_fieldText(tester, _ruleFieldKey), ' 手写规则 ');
    expect(workspace.worldNodes.single.ruleSummary, '手写规则');

    await tester.enterText(find.byKey(_ruleFieldKey), '手写规则');
    await tester.pump();
    expect(_fieldText(tester, _ruleFieldKey), '手写规则');
    expect(workspace.worldNodes.single.ruleSummary, '手写规则');

    final titleFieldKey = ValueKey<String>(
      '${WorldbuildingPage.titleFieldKey.value}-$_nodeId',
    );
    await tester.enterText(find.byKey(titleFieldKey), '新港规则');
    await tester.pump();
    expect(_fieldText(tester, titleFieldKey), '新港规则');
    expect(workspace.worldNodes.single.title, '新港规则');
  });

  testWidgets('切换设定节点时输入框显示各自字段，不残留上一节点内容', (tester) async {
    late String secondNodeId;
    await _pumpWorldbuilding(
      tester,
      seed: (store) {
        store.updateWorldNode(
          nodeId: _nodeId,
          title: '旧港规则',
          location: '旧港',
          type: '地点',
          detail: '旧港详情',
          summary: '旧港摘要',
          ruleSummary: '共用规则',
        );
        secondNodeId = store
            .createWorldNode(
              title: '第二节点',
              location: '新港',
              type: '地点',
              detail: '第二详情',
              summary: '第二摘要',
              ruleSummary: '共用规则',
            )!
            .id;
      },
    );
    final firstTitleKey = ValueKey<String>(
      '${WorldbuildingPage.titleFieldKey.value}-$_nodeId',
    );
    final secondTitleKey = ValueKey<String>(
      '${WorldbuildingPage.titleFieldKey.value}-$secondNodeId',
    );
    final firstTypeKey = ValueKey<String>(
      '${WorldbuildingPage.typeFieldKey.value}-$_nodeId',
    );
    final secondTypeKey = ValueKey<String>(
      '${WorldbuildingPage.typeFieldKey.value}-$secondNodeId',
    );
    const firstRuleKey = _ruleFieldKey;
    final secondRuleKey = ValueKey<String>(
      'worldbuilding-rule-field-$secondNodeId',
    );

    expect(_fieldText(tester, firstTitleKey), '旧港规则');
    await tester.enterText(find.byKey(firstRuleKey), '共用规则 ');
    await tester.enterText(find.byKey(firstTypeKey), '地点 ');
    await tester.enterText(find.byKey(firstTitleKey), '旧港新名');
    await tester.pump();
    expect(_fieldText(tester, firstRuleKey), '共用规则 ');

    await tester.tap(find.text('第二节点'));
    await tester.pumpAndSettle();
    expect(_fieldText(tester, secondTitleKey), '第二节点');
    expect(_fieldText(tester, secondTypeKey), '地点');
    expect(_fieldText(tester, secondRuleKey), '共用规则');

    await tester.enterText(find.byKey(secondTitleKey), '第二节点新名');
    await tester.pump();
    await tester.tap(find.text('旧港新名'));
    await tester.pumpAndSettle();
    expect(_fieldText(tester, firstTitleKey), '旧港新名');
    expect(_fieldText(tester, firstTypeKey), '地点');
    expect(_fieldText(tester, firstRuleKey), '共用规则');
  });

  testWidgets('搜索 0 条时搜索框与排序仍在，可退格修改并清空搜索', (tester) async {
    await _pumpWorldbuilding(tester);

    expect(find.byKey(WorldbuildingPage.searchFieldKey), findsOneWidget);
    expect(find.byType(AppListSortDropdown<WorldNodeRecord>), findsOneWidget);

    await tester.enterText(
      find.byKey(WorldbuildingPage.searchFieldKey),
      'zzzz',
    );
    await tester.pump();
    expect(find.byKey(WorldbuildingPage.searchFieldKey), findsOneWidget);
    expect(find.byType(AppListSortDropdown<WorldNodeRecord>), findsOneWidget);
    expect(find.text('没有匹配的设定'), findsOneWidget);
    expect(find.text('旧港规则'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    final searchField = tester.widget<TextField>(
      find.byKey(WorldbuildingPage.searchFieldKey),
    );
    expect(searchField.controller!.text, 'zzz');

    await tester.enterText(find.byKey(WorldbuildingPage.searchFieldKey), '旧港');
    await tester.pump();
    expect(find.text('旧港规则'), findsWidgets);

    await tester.enterText(
      find.byKey(WorldbuildingPage.searchFieldKey),
      '不存在的设定',
    );
    await tester.pump();
    expect(find.text('没有匹配的设定'), findsOneWidget);
    await tester.tap(find.byKey(WorldbuildingPage.clearSearchButtonKey));
    await tester.pump();
    expect(find.byKey(WorldbuildingPage.searchFieldKey), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(WorldbuildingPage.searchFieldKey))
          .controller!
          .text,
      isEmpty,
    );
    expect(find.text('旧港规则'), findsWidgets);
  });

  testWidgets('删除确认使用模态对话框并展示真实关联场景，确认后移除设定', (tester) async {
    final workspace = await _pumpWorldbuilding(
      tester,
      seed: (store) {
        store.setWorldNodeSceneLinked(
          nodeId: _nodeId,
          sceneId: 'scene-03-rain-dock',
          linked: true,
        );
      },
    );
    expect(workspace.worldNodes.single.linkedSceneIds, hasLength(2));

    await tester.tap(find.byKey(WorldbuildingPage.deleteButtonKey));
    await tester.pumpAndSettle();
    final dialog = find.byType(Dialog);
    expect(dialog, findsOneWidget);
    expect(
      find.descendant(of: dialog, matching: find.text('删除设定')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: dialog,
        matching: find.textContaining('第 3 章 · 证人房间对峙'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: dialog,
        matching: find.textContaining('第 3 章 · 雨夜码头'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.textContaining('阳台争执')),
      findsNothing,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(workspace.worldNodes, hasLength(1));

    await tester.tap(find.byKey(WorldbuildingPage.deleteButtonKey));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(workspace.worldNodes, isEmpty);
    expect(find.text('创建第一个设定'), findsOneWidget);
  });

  testWidgets('导航顶栏统一且世界观属于作品资料，无玻璃面板与虚假已保存底栏', (tester) async {
    await _pumpWorldbuilding(tester);

    final header = tester.widget<DesktopHeaderBar>(
      find.byType(DesktopHeaderBar),
    );
    expect(header.tabs, ['书架', '作品资料', '编辑']);
    expect(header.activeTabIndex, 1);
    expect(find.text('书架'), findsOneWidget);
    expect(find.text('作品资料'), findsOneWidget);
    expect(find.text('编辑'), findsOneWidget);
    expect(find.byType(BottomSpecBar), findsNothing);
    expect(find.textContaining('世界观资料已保存'), findsNothing);
    expect(find.textContaining('作品设定'), findsNothing);

    final palette = AppTheme.light().extension<DesktopPalette>()!;
    final panelColors = <Key, Color>{
      WorldbuildingPage.treePanelKey: palette.sidebar,
      WorldbuildingPage.detailPanelKey: palette.surface,
      WorldbuildingPage.rulesPanelKey: palette.surface,
    };
    for (final entry in panelColors.entries) {
      final panel = find.byKey(entry.key);
      expect(panel, findsOneWidget);
      expect(
        find.ancestor(of: panel, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
      expect(
        find.descendant(of: panel, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
      final container = tester.widget<Container>(panel);
      final decoration = container.decoration! as BoxDecoration;
      expect(decoration.color, entry.value);
    }
  });

  testWidgets('长章节不一次渲染所有场景，添加关联场景弹窗可搜索选择并解除关联', (tester) async {
    var targetSceneId = '';
    final workspace = await _pumpWorldbuilding(
      tester,
      seed: (store) {
        for (var i = 1; i <= 40; i++) {
          final scene = store.createSceneInProject(
            seededProjectId,
            '长章节场景 $i',
            chapterLabel: '第 ${i + 1} 章 / 场景 01',
          );
          if (scene != null && i == 17) {
            targetSceneId = scene.id;
          }
        }
      },
    );
    expect(workspace.scenes, hasLength(43));
    expect(targetSceneId, isNotEmpty);
    expect(find.byType(FilterChip), findsNothing);
    expect(find.byType(InputChip), findsOneWidget);
    expect(find.textContaining('长章节场景 40'), findsNothing);

    final addSceneButton = find.byKey(
      WorldbuildingPage.addLinkedSceneButtonKey,
    );
    await tester.ensureVisible(addSceneButton);
    await tester.pump();
    await tester.tap(addSceneButton);
    await tester.pumpAndSettle();

    final dialog = find.byType(Dialog);
    expect(dialog, findsOneWidget);
    expect(
      find.descendant(of: dialog, matching: find.text('添加关联场景')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.textContaining('证人房间对峙')),
      findsNothing,
    );
    expect(
      find.descendant(of: dialog, matching: find.byType(ListView)),
      findsOneWidget,
    );
    expect(
      find
          .descendant(of: dialog, matching: find.byType(CheckboxListTile))
          .evaluate()
          .length,
      lessThan(43),
    );
    expect(
      find.descendant(of: dialog, matching: find.textContaining('长章节场景 40')),
      findsNothing,
    );

    await tester.enterText(
      find.byKey(WorldbuildingPage.sceneSearchFieldKey),
      '长章节场景 17',
    );
    await tester.pump();
    final option = find.byKey(WorldbuildingPage.sceneOptionKey(targetSceneId));
    expect(option, findsOneWidget);
    expect(
      find.descendant(of: option, matching: find.textContaining('长章节场景 17')),
      findsOneWidget,
    );
    await tester.tap(option);
    await tester.pump();
    await tester.tap(find.byKey(WorldbuildingPage.confirmAddScenesButtonKey));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(InputChip), findsNWidgets(2));
    expect(workspace.worldNodes.single.linkedSceneIds, contains(targetSceneId));
    expect(
      find.descendant(
        of: find.byKey(WorldbuildingPage.rulesPanelKey),
        matching: find.textContaining('长章节场景 17'),
      ),
      findsOneWidget,
    );

    final unlinkButton = find.byKey(
      WorldbuildingPage.unlinkSceneButtonKey(targetSceneId),
    );
    await tester.ensureVisible(unlinkButton);
    await tester.pump();
    await tester.tap(unlinkButton);
    await tester.pumpAndSettle();
    expect(
      workspace.worldNodes.single.linkedSceneIds,
      isNot(contains(targetSceneId)),
    );
    expect(find.byType(InputChip), findsOneWidget);
  });
}

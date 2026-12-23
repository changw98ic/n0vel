import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/theme/app_design_tokens.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/desktop_theme.dart';
import 'package:novel_writer/domain/workspace_models.dart';
import 'package:novel_writer/features/workbench/domain/dialogue_parser.dart';
import 'package:novel_writer/features/workbench/domain/quick_mark_models.dart';
import 'package:novel_writer/features/workbench/domain/story_context_models.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_dialogue_panel.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_entity_hover_card.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_quick_mark_menu.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_story_context_drawer.dart';

const _prose = ContextEntityProvenance(
  sourceSceneLabel: '旧港渡口',
  kind: ContextProvenanceKind.committedProse,
);

const _author = ContextEntityProvenance(
  sourceSceneLabel: '世界设定',
  kind: ContextProvenanceKind.authorBible,
);

const _character = ContextEntityCard(
  id: 'lin',
  kind: ContextEntityKind.character,
  title: '林舟',
  subtitle: '渡船船工',
  provenance: ContextEntityProvenance(
    sourceSceneLabel: '旧港渡口',
    kind: ContextProvenanceKind.committedProse,
    conflictNote: '设定称钥匙已归还，正文仍由林舟持有',
  ),
  summary: '林舟接下了最后一趟渡船。',
  heldProps: ['铜钥匙'],
  relatedForeshadowing: ['船票背面的符号', '雨夜钟声', '封存的账簿'],
  details: ['夜间当值', '熟悉暗礁', '独自掌舵', '怕黑'],
);

const _continuity = ContextEntityCard(
  id: 'previous',
  kind: ContextEntityKind.continuitySummary,
  title: '上一场渡船失踪',
  provenance: _prose,
);

const _overdue = ContextEntityCard(
  id: 'ticket',
  kind: ContextEntityKind.foreshadowing,
  title: '船票符号待解释',
  provenance: _prose,
);

const _unresolved = ContextEntityCard(
  id: 'bell',
  kind: ContextEntityKind.foreshadowing,
  title: '钟声尚未揭晓',
  provenance: _prose,
);

const _resolved = ContextEntityCard(
  id: 'letters',
  kind: ContextEntityKind.foreshadowing,
  title: '旧信找到了收件人',
  provenance: _prose,
);

const _prop = ContextEntityCard(
  id: 'compass',
  kind: ContextEntityKind.prop,
  title: '罗盘',
  provenance: _author,
);

const _location = ContextEntityCard(
  id: 'lighthouse',
  kind: ContextEntityKind.location,
  title: '灯塔',
  provenance: _author,
);

const _worldRule = ContextEntityCard(
  id: 'tide',
  kind: ContextEntityKind.worldRule,
  title: '涨潮时封港',
  provenance: _author,
);

const _story = PointInTimeStoryContext(
  sceneId: 'return',
  sceneIndex: 2,
  entities: [_character, _prop, _location, _worldRule],
  continuitySummaries: [_continuity],
  overdueForeshadowing: [_overdue],
  unresolvedForeshadowing: [_overdue, _unresolved],
  resolvedForeshadowing: [_resolved],
);

const _hints = [
  ForeshadowingTriggerHint(
    foreshadowingId: 'ticket',
    hint: '船票符号',
    plantedInSceneLabel: '旧港渡口',
    matchedKeywords: ['船票'],
    isOverdue: false,
  ),
  ForeshadowingTriggerHint(
    foreshadowingId: 'bell',
    hint: '钟声',
    plantedInSceneLabel: '雨夜',
    matchedKeywords: ['钟声'],
    isOverdue: true,
  ),
];

Widget _host(ThemeData theme, Widget child) => MaterialApp(
  theme: theme,
  home: Scaffold(body: Center(child: child)),
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

double _contrast(Color first, Color second) {
  final a = first.computeLuminance();
  final b = second.computeLuminance();
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}

void main() {
  testWidgets('dialogue scrolls to a newly active offscreen segment', (
    tester,
  ) async {
    final segments = [
      for (var index = 1; index <= 20; index++)
        DialogueSegment(
          index: index,
          startOffset: (index - 1) * 7,
          endOffset: index * 7,
          quoteText: '「第 $index 条」',
          innerText: '第 $index 条',
          paragraphIndex: index,
        ),
    ];
    Widget panel(int active) => _host(
      AppTheme.light(),
      SizedBox(
        height: 300,
        child: WorkbenchDialoguePanel(
          segments: segments,
          diagnostics: const [],
          knownCharacterNames: const [],
          activeSegmentIndex: active,
          onSelectSegment: (_) {},
          onAssignSpeaker: (_, _) async {},
          onClearManualSpeaker: (_) async {},
          onSelectDiagnostic: (_) {},
          onClose: () {},
        ),
      ),
    );
    final last = find.text('第 20 条').hitTestable();
    await tester.pumpWidget(panel(1));
    expect(last, findsNothing);
    await tester.pumpWidget(panel(20));
    await tester.pumpAndSettle();
    expect(last, findsOneWidget);
  });

  testWidgets('dialogue title separates dialogue and written content counts', (
    tester,
  ) async {
    final segments = [
      const DialogueSegment(
        index: 1,
        startOffset: 0,
        endOffset: 5,
        quoteText: '“走吧。”',
        innerText: '走吧。',
        paragraphIndex: 1,
        classification: DialogueClassification.spoken,
      ),
      for (var index = 2; index <= 3; index++)
        DialogueSegment(
          index: index,
          startOffset: (index - 1) * 7,
          endOffset: index * 7,
          quoteText: '「第 $index 条」',
          innerText: '第 $index 条',
          paragraphIndex: index,
        ),
      const DialogueSegment(
        index: 4,
        startOffset: 21,
        endOffset: 28,
        quoteText: '“林小”',
        innerText: '林小',
        paragraphIndex: 4,
        classification: DialogueClassification.written,
      ),
    ];
    await tester.pumpWidget(
      _host(
        AppTheme.light(),
        SizedBox(
          height: 300,
          child: WorkbenchDialoguePanel(
            segments: segments,
            diagnostics: const [],
            knownCharacterNames: const [],
            activeSegmentIndex: null,
            onSelectSegment: (_) {},
            onAssignSpeaker: (_, _) async {},
            onClearManualSpeaker: (_) async {},
            onSelectDiagnostic: (_) {},
            onClose: () {},
          ),
        ),
      ),
    );
    expect(find.text('对白（3） · 书写内容（1）'), findsOneWidget);
  });

  for (final (label, theme) in [
    ('light', AppTheme.light()),
    ('dark', AppTheme.dark()),
  ]) {
    group(label, () {
      testWidgets('quick mark picker returns a preset or a confirmed note', (
        tester,
      ) async {
        ({QuickMarkCategory category, String note})? result;
        String? editedNote;
        await tester.pumpWidget(
          _host(
            theme,
            Builder(
              builder: (context) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () async {
                      result = await showQuickMarkPickerPopover(
                        context,
                        anchor: const Offset(170, 120),
                      );
                    },
                    child: const Text('选择标注'),
                  ),
                  TextButton(
                    onPressed: () async {
                      editedNote = await showQuickMarkNoteDialog(
                        context,
                        initialNote: '保留的说明',
                      );
                    },
                    child: const Text('编辑说明'),
                  ),
                ],
              ),
            ),
          ),
        );

        await _tap(tester, find.text('选择标注'));
        for (final category in QuickMarkCategory.values) {
          if (category == QuickMarkCategory.custom) continue;
          expect(find.text(category.label).hitTestable(), findsOneWidget);
        }
        final confirm = find.widgetWithText(FilledButton, '添加标注');
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await _tap(tester, find.text(QuickMarkCategory.typo.label));
        expect(result, isNull);
        expect(find.byType(TextField), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          QuickMarkCategory.typo.label,
        );
        await _tap(tester, find.text(QuickMarkCategory.pacing.label));
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          '${QuickMarkCategory.typo.label}；${QuickMarkCategory.pacing.label}',
        );
        await _tap(tester, confirm);
        expect(result, (
          category: QuickMarkCategory.typo,
          note:
              '${QuickMarkCategory.typo.label}；${QuickMarkCategory.pacing.label}',
        ));

        await _tap(tester, find.text('选择标注'));
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await tester.enterText(find.byType(TextField), '    ');
        await tester.pump();
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(confirm, findsOneWidget);
        await tester.enterText(find.byType(TextField), '  交代船票来源  ');
        await tester.pump();
        await _tap(tester, confirm);
        expect(result, (category: QuickMarkCategory.custom, note: '交代船票来源'));

        await _tap(tester, find.text('选择标注'));
        await _tap(tester, find.text('取消'));
        expect(result, isNull);

        await _tap(tester, find.text('编辑说明'));
        expect(find.text('保留的说明'), findsOneWidget);
        await _tap(tester, find.text('确认'));
        expect(editedNote, '保留的说明');
      });

      testWidgets(
        'editor right-click menu keeps editing and selection actions',
        (tester) async {
          final controller = TextEditingController(
            text: 'first passage and the rest',
          );
          addTearDown(controller.dispose);
          final editor = find.byType(EditableText);
          var askedAi = false;
          var savedSubScene = false;
          ({QuickMarkCategory category, String note})? selectedMark;
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            (call) async =>
                call.method == 'Clipboard.hasStrings' ? {'value': true} : null,
          );
          await tester.pumpWidget(
            _host(
              theme.copyWith(platform: TargetPlatform.linux),
              SizedBox(
                width: DesktopLayoutTokens.workbenchToolWindowWidth,
                child: TextField(
                  controller: controller,
                  contextMenuBuilder: (context, editableTextState) =>
                      buildWorkbenchSelectionContextMenu(
                        context,
                        editableTextState,
                        onQuickMark: (category, note) =>
                            selectedMark = (category: category, note: note),
                        onAskAiAboutSelection: () => askedAi = true,
                        onSaveAsSubScene: () => savedSubScene = true,
                      ),
                ),
              ),
            ),
          );
          final editable = tester.state<EditableTextState>(editor);

          Future<void> showMenuForSelection(TextSelection selection) async {
            editable.hideToolbar();
            await tester.pumpAndSettle();
            await _tap(tester, editor);
            controller.selection = selection;
            await tester.pumpAndSettle();
            expect(editable.showToolbar(), isTrue);
            await tester.pumpAndSettle();
          }

          await _tap(tester, editor);
          controller.selection = const TextSelection(
            baseOffset: 0,
            extentOffset: 13,
          );
          await tester.pumpAndSettle();
          await tester.tapAt(
            tester.getTopLeft(editor) + const Offset(32, 8),
            buttons: kSecondaryMouseButton,
            kind: PointerDeviceKind.mouse,
          );
          await tester.pumpAndSettle();
          for (final label in [
            '剪切',
            '复制',
            '粘贴',
            '全选',
            '快速标注',
            '带入 AI 对话讨论',
            '保存为分场',
          ]) {
            expect(find.text(label), findsOneWidget);
          }
          await _tap(tester, find.text('带入 AI 对话讨论'));
          expect(askedAi, isTrue);

          await showMenuForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 13),
          );
          await _tap(tester, find.text('保存为分场'));
          expect(savedSubScene, isTrue);

          await showMenuForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 13),
          );
          await _tap(tester, find.text('快速标注'));
          await _tap(tester, find.text(QuickMarkCategory.pacing.label));
          expect(selectedMark, isNull);
          expect(find.text('添加标注'), findsNWidgets(2));
          await _tap(tester, find.widgetWithText(FilledButton, '添加标注'));
          expect(selectedMark, (
            category: QuickMarkCategory.pacing,
            note: QuickMarkCategory.pacing.label,
          ));

          await showMenuForSelection(const TextSelection.collapsed(offset: 4));
          expect(find.text('全选'), findsOneWidget);
          expect(find.text('快速标注'), findsNothing);
          expect(find.text('带入 AI 对话讨论'), findsNothing);
          expect(find.text('保存为分场'), findsNothing);
        },
      );

      testWidgets('dialogue filters, selects, assigns and clears speakers', (
        tester,
      ) async {
        const manual = DialogueSegment(
          index: 1,
          startOffset: 0,
          endOffset: 6,
          quoteText: '「我们走吧」',
          innerText: '我们走吧',
          paragraphIndex: 1,
          speaker: '林舟',
          isSpeakerManual: true,
        );
        const pending = DialogueSegment(
          index: 2,
          startOffset: 7,
          endOffset: 13,
          quoteText: '「船还没到」',
          innerText: '船还没到',
          paragraphIndex: 2,
        );
        const diagnostic = DialogueDiagnostic(
          segmentIndex: 2,
          startOffset: 7,
          endOffset: 13,
          kind: DialogueDiagnosticKind.repeatedOpening,
          message: '近期对白使用了相同开头',
        );
        DialogueSegment? selected;
        DialogueSegment? cleared;
        DialogueDiagnostic? selectedDiagnostic;
        final assignments = <(DialogueSegment, String)>[];
        var closed = false;

        await tester.pumpWidget(
          _host(
            theme,
            WorkbenchDialoguePanel(
              segments: const [manual, pending],
              diagnostics: const [diagnostic],
              knownCharacterNames: const ['林舟', '周十'],
              activeSegmentIndex: manual.index,
              onSelectSegment: (segment) => selected = segment,
              onAssignSpeaker: (segment, name) async =>
                  assignments.add((segment, name)),
              onClearManualSpeaker: (segment) async => cleared = segment,
              onSelectDiagnostic: (issue) => selectedDiagnostic = issue,
              onClose: () => closed = true,
            ),
          ),
        );

        expect(find.text('对白（2）'), findsOneWidget);
        expect(find.text('林舟'), findsNWidgets(2));
        expect(find.text('待确认'), findsNWidgets(2));
        expect(find.byTooltip('已手动指定'), findsOneWidget);

        await _tap(tester, find.widgetWithText(ChoiceChip, '林舟'));
        expect(find.text('船还没到'), findsNothing);
        await _tap(tester, find.text('我们走吧'));
        expect(selected, manual);

        await _tap(tester, find.widgetWithText(ChoiceChip, '待确认'));
        expect(find.text('我们走吧'), findsNothing);
        await _tap(tester, find.text('船还没到'));
        expect(selected, pending);

        await _tap(tester, find.byTooltip('指定第 2 条对白的说话人'));
        expect(find.text('清除手动指定'), findsNothing);
        await _tap(tester, find.text('周十'));
        expect(assignments, [(pending, '周十')]);

        await _tap(tester, find.byTooltip('指定第 2 条对白的说话人'));
        await _tap(tester, find.text('自定义说话人…'));
        await tester.enterText(find.byType(TextField), '码头守夜人');
        await tester.pump();
        await _tap(tester, find.text('确认'));
        expect(assignments, [(pending, '周十'), (pending, '码头守夜人')]);

        await _tap(tester, find.widgetWithText(ChoiceChip, '全部'));
        await _tap(tester, find.byTooltip('指定第 1 条对白的说话人'));
        await _tap(tester, find.text('清除手动指定'));
        expect(cleared, manual);

        await _tap(tester, find.text('对白提示 · 1'));
        await _tap(tester, find.text('#2 · 近期对白使用了相同开头'));
        expect(selectedDiagnostic, diagnostic);
        await _tap(tester, find.byTooltip('关闭对白模式'));
        expect(closed, isTrue);
      });

      testWidgets('dialogue speaker picker searches aliases and profiles', (
        tester,
      ) async {
        const pending = DialogueSegment(
          index: 1,
          startOffset: 0,
          endOffset: 6,
          quoteText: '「我们走吧」',
          innerText: '我们走吧',
          paragraphIndex: 1,
        );
        final assignments = <(DialogueSegment, String)>[];
        await tester.pumpWidget(
          _host(
            theme,
            WorkbenchDialoguePanel(
              segments: const [pending],
              diagnostics: const [],
              knownCharacterNames: const ['林舟（阿舟）', '周十'],
              characters: const [
                CharacterRecord(
                  id: 'lin',
                  name: '林舟（阿舟）',
                  role: '渡船船工',
                  summary: '熟悉暗礁和潮汐。',
                ),
                CharacterRecord(id: 'zhou', name: '周十', role: '码头账房'),
              ],
              activeSegmentIndex: pending.index,
              onSelectSegment: (_) {},
              onAssignSpeaker: (segment, name) async =>
                  assignments.add((segment, name)),
              onClearManualSpeaker: (_) async {},
              onSelectDiagnostic: (_) {},
              onClose: () {},
            ),
          ),
        );

        await _tap(tester, find.byTooltip('指定第 1 条对白的说话人'));
        expect(find.text('渡船船工'), findsOneWidget);
        expect(find.text('码头账房'), findsOneWidget);
        final searchField = find.byKey(
          WorkbenchDialoguePanel.speakerSearchFieldKey,
        );

        await tester.enterText(searchField, '阿舟');
        await tester.pumpAndSettle();
        expect(find.text('林舟（阿舟）'), findsOneWidget);
        expect(find.text('周十'), findsNothing);

        await tester.enterText(searchField, '暗礁');
        await tester.pumpAndSettle();
        expect(find.text('林舟（阿舟）'), findsOneWidget);
        await _tap(tester, find.text('林舟（阿舟）'));
        expect(assignments, [(pending, '林舟（阿舟）')]);

        await _tap(tester, find.byTooltip('指定第 1 条对白的说话人'));
        await tester.enterText(
          find.byKey(WorkbenchDialoguePanel.speakerSearchFieldKey),
          '码头账房',
        );
        await tester.pumpAndSettle();
        expect(find.text('周十'), findsOneWidget);
        await _tap(tester, find.text('周十'));
        expect(assignments, [(pending, '林舟（阿舟）'), (pending, '周十')]);

        await _tap(tester, find.byTooltip('指定第 1 条对白的说话人'));
        await tester.enterText(
          find.byKey(WorkbenchDialoguePanel.speakerSearchFieldKey),
          '不存在的人',
        );
        await tester.pumpAndSettle();
        expect(find.text('没有找到匹配的人物'), findsOneWidget);
        await _tap(tester, find.text('自定义说话人…'));
        await tester.enterText(find.byType(TextField), '码头守夜人');
        await tester.pump();
        await _tap(tester, find.text('确认'));
        expect(assignments.last, (pending, '码头守夜人'));
      });

      testWidgets('hover card shows point-in-time details and provenance', (
        tester,
      ) async {
        var opened = false;
        var dismissed = false;
        await tester.pumpWidget(
          _host(
            theme,
            WorkbenchEntityHoverCard(
              card: _character,
              onOpenDrawer: () => opened = true,
              onDismiss: () => dismissed = true,
            ),
          ),
        );

        expect(
          tester.getSize(find.byType(WorkbenchEntityHoverCard)).width,
          lessThanOrEqualTo(320),
        );
        expect(
          tester.getSize(find.byType(WorkbenchEntityHoverCard)).height,
          lessThanOrEqualTo(360),
        );
        for (final text in [
          '人物',
          _character.title,
          _character.subtitle,
          _character.summary,
          '此时持有',
          '铜钥匙',
          '关联伏笔',
          '船票背面的符号',
          '雨夜钟声',
          '独自掌舵',
          _character.provenance.conflictNote!,
          '来源：旧港渡口 · 已定稿正文',
        ]) {
          expect(find.text(text), findsOneWidget);
        }
        expect(find.text('封存的账簿'), findsNothing);
        expect(find.text('怕黑'), findsNothing);
        await tester.ensureVisible(find.text('查看详情'));
        await tester.pump();
        await _tap(tester, find.text('查看详情'));
        await tester.ensureVisible(find.byTooltip('关闭资料卡'));
        await tester.pump();
        await _tap(tester, find.byTooltip('关闭资料卡'));
        expect(opened && dismissed, isTrue);

        await tester.pumpWidget(
          _host(theme, const WorkbenchEntityHoverCard(card: _prop)),
        );
        expect(find.text('来源：世界设定 · 作者设定'), findsOneWidget);
        expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
      });

      testWidgets('story drawer switches tabs and opens a focused entity', (
        tester,
      ) async {
        var closed = false;
        var opened = false;
        WorkbenchStoryContextDrawer drawer({
          PointInTimeStoryContext? data = _story,
          String? focusedId,
          int focusRequest = 0,
        }) => WorkbenchStoryContextDrawer(
          contextData: data,
          initialFocusedEntityId: focusedId,
          focusRequest: focusRequest,
          onClose: () => closed = true,
          onOpenCharacters: () => opened = true,
        );

        await tester.pumpWidget(_host(theme, drawer()));
        expect(find.text('设定与目标'), findsOneWidget);
        expect(find.text(_continuity.title), findsOneWidget);
        await _tap(tester, find.text('伏笔追踪'));
        for (final group in ['疑似遗忘', '未回收', '已回收']) {
          expect(find.text(group), findsOneWidget);
        }
        for (final card in [_overdue, _unresolved, _resolved]) {
          expect(find.text(card.title), findsOneWidget);
        }

        await _tap(tester, find.text('人物与设定'));
        expect(find.text(_character.title), findsOneWidget);
        expect(find.text(_character.subtitle), findsOneWidget);
        expect(find.text('此时持有'), findsNothing);
        expect(find.text('铜钥匙'), findsNothing);
        expect(find.text('来源：世界设定 · 作者设定'), findsNWidgets(3));
        await _tap(
          tester,
          find.byKey(const ValueKey<String>('story-context-entity-toggle-lin')),
        );
        expect(find.text('此时持有'), findsOneWidget);
        expect(find.text('铜钥匙'), findsOneWidget);
        expect(find.text(_character.provenance.conflictNote!), findsOneWidget);
        expect(find.text('来源：旧港渡口 · 已定稿正文'), findsOneWidget);
        expect(find.text('封存的账簿'), findsOneWidget);
        expect(find.text('怕黑'), findsOneWidget);
        expect(find.text('来源：世界设定 · 作者设定'), findsNWidgets(3));
        await _tap(
          tester,
          find.byKey(const ValueKey<String>('story-context-entity-toggle-lin')),
        );
        expect(find.text('此时持有'), findsNothing);
        expect(find.text('来源：旧港渡口 · 已定稿正文'), findsNothing);
        await _tap(tester, find.text('打开人物库'));
        expect(opened, isTrue);

        await tester.pumpWidget(_host(theme, drawer(focusedId: _character.id)));
        await tester.pumpAndSettle();
        expect(find.text(_character.title).hitTestable(), findsOneWidget);
        expect(find.text('此时持有'), findsOneWidget);
        expect(find.text(_continuity.title), findsNothing);

        await _tap(tester, find.text('前情记忆'));
        expect(find.text(_continuity.title), findsOneWidget);
        await tester.pumpWidget(_host(theme, drawer(focusedId: _worldRule.id)));
        await tester.pumpAndSettle();
        expect(find.text(_worldRule.title).hitTestable(), findsOneWidget);
        expect(find.text(_continuity.title), findsNothing);
        await _tap(tester, find.text('前情记忆'));
        expect(find.text(_continuity.title), findsOneWidget);
        await tester.pumpWidget(
          _host(theme, drawer(focusedId: _worldRule.id, focusRequest: 1)),
        );
        await tester.pumpAndSettle();
        expect(find.text(_worldRule.title).hitTestable(), findsOneWidget);
        expect(find.text(_continuity.title), findsNothing);
        await _tap(tester, find.byTooltip('关闭故事上下文'));
        expect(closed, isTrue);

        await tester.pumpWidget(_host(theme, drawer(data: null)));
        expect(find.text('本场暂无故事上下文'), findsOneWidget);
      });

      testWidgets(
        'story drawer folds character profiles and keeps project-library entities collapsed',
        (tester) async {
          const ch1Char = ContextEntityCard(
            id: 'ch1-char',
            kind: ContextEntityKind.character,
            title: '本章角色',
            provenance: ContextEntityProvenance(
              sourceSceneLabel: '作者设定',
              kind: ContextProvenanceKind.authorBible,
            ),
            scope: ContextEntityScope.currentScene,
          );
          const ch2OnlyChar = ContextEntityCard(
            id: 'ch2-only',
            kind: ContextEntityKind.character,
            title: '次章独有角色',
            provenance: ContextEntityProvenance(
              sourceSceneLabel: '作者设定',
              kind: ContextProvenanceKind.authorBible,
            ),
            scope: ContextEntityScope.projectLibrary,
          );
          const scopedStory = PointInTimeStoryContext(
            sceneId: 'scene-1',
            sceneIndex: 0,
            entities: [ch1Char, ch2OnlyChar],
          );

          await tester.pumpWidget(
            _host(
              theme,
              WorkbenchStoryContextDrawer(
                contextData: scopedStory,
                onClose: () {},
              ),
            ),
          );
          await _tap(tester, find.text('人物与设定'));

          expect(find.text('本章角色'), findsOneWidget);
          expect(find.text('次章独有角色'), findsNothing);
          expect(find.text('来源：作者设定'), findsNothing);
          await _tap(
            tester,
            find.byKey(
              const ValueKey<String>('story-context-entity-toggle-ch1-char'),
            ),
          );
          expect(find.text('来源：作者设定'), findsOneWidget);
          expect(find.text('来源：作者设定 · 作者设定'), findsNothing);
          expect(find.text('项目资料（全书 · 1）'), findsOneWidget);

          await _tap(
            tester,
            find.byKey(
              const ValueKey<String>('story-context-project-library-toggle'),
            ),
          );
          expect(find.text('次章独有角色'), findsOneWidget);
        },
      );

      testWidgets('foreshadowing hint is compact, actionable and dismissible', (
        tester,
      ) async {
        var inspected = false;
        var dismissed = false;
        await tester.pumpWidget(
          _host(
            theme,
            SizedBox(
              width: DesktopLayoutTokens.workbenchToolWindowWidth,
              child: WorkbenchForeshadowingHintBanner(
                hints: _hints,
                onInspect: () => inspected = true,
                onDismiss: () => dismissed = true,
              ),
            ),
          ),
        );

        final summary = find.text('命中伏笔：「船票符号」（埋于 旧港渡口）');
        expect(tester.widget<Text>(summary).maxLines, 1);
        expect(find.text('等 2 条'), findsOneWidget);
        expect(find.text('疑似遗忘'), findsOneWidget);
        await _tap(tester, find.text('查看'));
        await _tap(tester, find.byTooltip('关闭伏笔提示'));
        expect(inspected && dismissed, isTrue);
      });

      test('panel text and status colors meet AA thresholds', () {
        final palette = theme.extension<DesktopPalette>()!;
        final warningSurface = Color.alphaBlend(
          palette.danger.withValues(alpha: AppDesignTokens.shadowMdAlpha),
          palette.elevated,
        );
        final materialLabel = theme.textTheme.labelMedium!.color!;
        for (final (ink, paper) in [
          (palette.foregroundPrimary, palette.surface),
          (palette.foregroundPrimary, palette.elevated),
          (palette.foregroundPrimary, palette.subtle),
          (materialLabel, palette.surface),
          (materialLabel, palette.elevated),
          (materialLabel, palette.subtle),
          (materialLabel, warningSurface),
          (palette.primary, palette.surface),
          (palette.primary, palette.elevated),
          (palette.foregroundInverse, palette.buttonPrimaryFill),
        ]) {
          expect(_contrast(ink, paper), greaterThanOrEqualTo(4.5));
        }
        expect(
          _contrast(palette.danger, warningSurface),
          greaterThanOrEqualTo(3),
        );
      });
    });
  }
}

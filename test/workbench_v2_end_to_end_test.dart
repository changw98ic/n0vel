import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/events/app_event_bus.dart';
import 'package:novel_writer/app/llm/app_llm_client.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_version_storage.dart';
import 'package:novel_writer/app/state/app_version_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/story_arc_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/desktop_theme.dart';
import 'package:novel_writer/features/story_generation/data/narrative_arc_models.dart';
import 'package:novel_writer/features/workbench/data/chapter_quality_report_store.dart';
import 'package:novel_writer/features/workbench/data/dialogue_speaker_store.dart';
import 'package:novel_writer/features/workbench/data/quick_mark_store.dart';
import 'package:novel_writer/features/workbench/domain/chapter_quality_report_models.dart';
import 'package:novel_writer/features/workbench/domain/quick_mark_models.dart';
import 'package:novel_writer/features/workbench/editor/workbench_editor_controller.dart';
import 'package:novel_writer/features/workbench/editor/workbench_editor_view.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_ai_review_dialog.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_command_palette.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_dialogue_panel.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_entity_hover_card.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_revision_studio_drawer.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_shell_page.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_story_context_drawer.dart';

import 'test_support/fake_app_llm_client.dart';
import 'test_support/literary_quality_test_data.dart';
import 'test_support/test_registry.dart';

final _field = find.byKey(WorkbenchShellPage.editorTextFieldKey);
final _editor = find.byType(WorkbenchEditor);
final _studio = find.byType(WorkbenchRevisionStudioDrawer);

void main() {
  testWidgets(
    'quick marks share batch review and preserve the original before writing',
    (tester) async {
      const original = '柳溪推开旧门。沈渡扶住椅背。';
      final llm = FakeAppLlmClient(
        responder: (_) => const AppLlmChatResult.success(text: '铁门'),
      );
      final registry = await _start(tester, original, llm: llm, aiReady: true);
      final marks = registry.resolve<QuickMarkStore>();
      final draft = registry.resolve<AppDraftStore>();
      final versions = registry.resolve<AppVersionStore>();

      _controller(tester).selection = const TextSelection(
        baseOffset: 4,
        extentOffset: 6,
      );
      await _shortcut(tester, LogicalKeyboardKey.keyM, shift: true);
      await _tap(tester, find.text('错别字'));
      await _tap(tester, find.text('确认'));
      expect(marks.openAnnotations.single.anchor.quotedText, '旧门');
      expect(
        _styledText(tester).any(
          (span) =>
              span.text == '旧门' &&
              span.style?.decoration == TextDecoration.underline,
        ),
        isTrue,
      );

      final editor = tester.state<WorkbenchEditorState>(_editor);
      final chair = original.indexOf('椅背');
      _controller(tester).selection = TextSelection.collapsed(offset: chair);
      final point = editor
          .boundingBoxForRange(
            TextRange(start: chair, end: chair + '椅背'.length),
          )!
          .center;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      final mouse = await tester.startGesture(
        point,
        kind: PointerDeviceKind.mouse,
      );
      await mouse.up();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      await _tap(tester, find.text('表达不自然'));
      await _tap(tester, find.text('确认'));
      expect(marks.openAnnotations, hasLength(2));
      expect(marks.openAnnotations.last.anchor.quotedText, '沈渡扶住椅背。');

      await _shortcut(tester, LogicalKeyboardKey.keyJ, shift: true);
      expect(_studio, findsOneWidget);
      expect(find.text('待处理 2 · 已解决 0'), findsOneWidget);
      await _tap(tester, find.text('全选待处理'));
      await _tap(tester, find.text('AI 批量修订'));
      final review = find.byType(WorkbenchAiReviewDialog);
      expect(review, findsOneWidget);
      expect(llm.requests, hasLength(2));
      expect(
        versions.entries.where(
          (entry) => entry.kind == VersionSnapshotKind.preAiBatch,
        ),
        isEmpty,
      );
      expect(draft.snapshot.text, original);
      await _tap(
        tester,
        find.descendant(of: review, matching: find.byType(Checkbox)).last,
      );

      final protectedAtWrite = <VersionEntry>[];
      draft.addListener(() {
        if (draft.snapshot.text != original && protectedAtWrite.isEmpty) {
          protectedAtWrite.addAll(
            versions.entries.where(
              (entry) => entry.kind == VersionSnapshotKind.preAiBatch,
            ),
          );
        }
      });
      await _tap(tester, find.text('接受变更'));
      expect(protectedAtWrite.single.label, 'AI 批量修订前恢复点');
      expect(protectedAtWrite.single.content, original);
      expect(_controller(tester).text, '柳溪推开铁门。沈渡扶住椅背。');
      expect(marks.annotations.map((mark) => mark.status), [
        QuickMarkStatus.resolved,
        QuickMarkStatus.open,
      ]);
      expect(find.text('待处理 1 · 已解决 1'), findsOneWidget);
      expect(
        tester
            .widget<Checkbox>(
              find
                  .descendant(of: _studio, matching: find.byType(Checkbox))
                  .last,
            )
            .value,
        isFalse,
      );
    },
  );

  for (final theme in [AppTheme.light(), AppTheme.dark()]) {
    testWidgets(
      'anchor warnings remain readable in ${theme.brightness.name} mode',
      (tester) async {
        const original = '这里的文字需要标注。';
        final registry = await _start(tester, original, theme: theme);
        await registry.resolve<QuickMarkStore>().addAnnotation(
          category: QuickMarkCategory.typo,
          documentText: original,
          startOffset: 0,
          endOffset: original.length,
        );
        await tester.enterText(_field, '雨停了。');
        await tester.pump(const Duration(milliseconds: 300));
        await _shortcut(tester, LogicalKeyboardKey.keyJ, shift: true);
        final label = find.text('锚点需修复');
        final color = tester.widget<Text>(label).style!.color!;
        final badge = find.ancestor(
          of: label,
          matching: find.byType(DecoratedBox),
        );
        final palette = desktopPalette(tester.element(label));
        expect(
          tester
              .widgetList<DecoratedBox>(badge)
              .any(
                (widget) =>
                    (widget.decoration as BoxDecoration).color ==
                    palette.surface,
              ),
          isTrue,
        );
        final lighter = palette.surface.computeLuminance() + 0.05;
        final darker = color.computeLuminance() + 0.05;
        final contrast = lighter > darker ? lighter / darker : darker / lighter;
        expect(contrast, greaterThanOrEqualTo(4.5));
      },
    );
  }

  testWidgets(
    'batch review resolves checked unchanged blocks and stays behind another route',
    (tester) async {
      const original = '柳溪推开旧门。沈渡扶住椅背。';
      final later = Completer<AppLlmChatResult>();
      var requests = 0;
      final llm = FakeAppLlmClient(
        responder: (_) => switch (requests++) {
          0 => const AppLlmChatResult.success(text: '旧门'),
          1 => const AppLlmChatResult.success(text: '椅背'),
          _ => later.future,
        },
      );
      final registry = await _start(
        tester,
        original,
        llm: llm,
        aiReady: true,
        prepare: (registry) => registry
            .resolve<AppSettingsStore>()
            .setAutoChapterRatingEnabled(false),
      );
      final marks = registry.resolve<QuickMarkStore>();
      for (final excerpt in ['旧门', '椅背']) {
        final start = original.indexOf(excerpt);
        await marks.addAnnotation(
          category: QuickMarkCategory.typo,
          documentText: original,
          startOffset: start,
          endOffset: start + excerpt.length,
        );
      }
      await _shortcut(tester, LogicalKeyboardKey.keyJ, shift: true);
      await _tap(tester, find.text('全选待处理'));
      await _tap(tester, find.text('AI 批量修订'));
      final review = find.byType(WorkbenchAiReviewDialog);
      await _tap(
        tester,
        find.descendant(of: review, matching: find.byType(Checkbox)).last,
      );
      await _tap(tester, find.text('接受变更'));
      expect(_controller(tester).text, original);
      expect(marks.annotations.map((mark) => mark.status), [
        QuickMarkStatus.resolved,
        QuickMarkStatus.open,
      ]);
      expect(
        tester.widget<WorkbenchEditor>(_editor).focusNode.hasFocus,
        isTrue,
      );

      await _tap(tester, find.text('全选待处理'));
      await _tap(tester, find.text('AI 批量修订'));
      expect(llm.requests, hasLength(3));
      final navigator = Navigator.of(
        tester.element(find.byType(WorkbenchShellPage)),
      );
      unawaited(
        navigator.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('另一个页面')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      later.complete(const AppLlmChatResult.success(text: '栏杆'));
      await tester.pumpAndSettle();
      expect(find.text('另一个页面'), findsOneWidget);
      expect(review, findsNothing);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(review, findsNothing);
      expect(_controller(tester).text, original);
      expect(marks.openAnnotations.single.anchor.quotedText, '椅背');
    },
  );

  testWidgets(
    'macOS control-click opens a quick mark picker at the clicked clause',
    (tester) async {
      const original = '柳溪推开门。地板响了一声。';
      final registry = await _start(tester, original);
      final editor = tester.state<WorkbenchEditorState>(_editor);
      final start = original.indexOf('地板');
      final point = editor
          .boundingBoxForRange(
            TextRange(start: start, end: start + '地板'.length),
          )!
          .center;
      _controller(tester).selection = const TextSelection.collapsed(offset: 0);
      var clickTime = 0;
      Future<void> controlClick(Offset position, int buttons) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        final pointer = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: buttons,
        );
        await pointer.down(
          position,
          timeStamp: Duration(milliseconds: ++clickTime),
        );
        await pointer.up(timeStamp: Duration(milliseconds: ++clickTime));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }

      await controlClick(point.translate(220, 0), kPrimaryMouseButton);
      expect(find.text('剧情逻辑问题'), findsNothing);
      for (final buttons in [kPrimaryMouseButton, kSecondaryMouseButton]) {
        _controller(tester).selection = const TextSelection.collapsed(
          offset: 0,
        );
        await controlClick(point, buttons);
        expect(find.text('快速标注'), findsNothing);
        expect(find.text('添加标注'), findsOneWidget);
        await _tap(tester, find.text('剧情逻辑问题'));
        await _tap(tester, find.text('确认'));
      }
      final marks = registry.resolve<QuickMarkStore>().openAnnotations;
      expect(marks.map((mark) => mark.anchor.quotedText), [
        '地板响了一声。',
        '地板响了一声。',
      ]);
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );

  testWidgets('quick mark selects the preceding clause at its end', (
    tester,
  ) async {
    const original = '旧门关上了。新门打开了。\n\n雨停了。';
    final registry = await _start(tester, original);
    final controller = _controller(tester);
    controller.selection = TextSelection.collapsed(
      offset: original.indexOf('\n\n') + 1,
    );
    await _shortcut(tester, LogicalKeyboardKey.keyM, shift: true);
    expect(find.text('错别字'), findsNothing);

    controller.selection = TextSelection.collapsed(
      offset: original.indexOf('新门'),
    );
    await _shortcut(tester, LogicalKeyboardKey.keyM, shift: true);
    expect(find.text('添加标注'), findsOneWidget);
    await _tap(tester, find.text('错别字'));
    await _tap(tester, find.text('确认'));
    final marks = registry.resolve<QuickMarkStore>();
    expect(marks.openAnnotations.single.anchor.quotedText, '旧门关上了。');
    final workspace = registry.resolve<AppWorkspaceStore>();
    final scene = workspace.currentSceneOrNull!;
    await tester.enterText(_field, '昨$original');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    workspace.createScene('下一场');
    await tester.pumpAndSettle();
    expect(marks.openAnnotations, isEmpty);
    workspace.updateCurrentScene(
      sceneId: scene.id,
      recentLocation: scene.displayLocation,
    );
    await tester.pumpAndSettle();
    expect(marks.openAnnotations.single.anchor.effectiveStart, 1);
  });

  testWidgets(
    'macOS Option brackets leave dialogue navigation to F8',
    (tester) async {
      const original = '“请等一下。”\n“水位开始涨了。”';
      await _start(tester, original);
      final controller = _controller(tester);
      controller.selection = const TextSelection.collapsed(offset: 0);
      await _shortcut(tester, LogicalKeyboardKey.keyD, shift: true);
      for (final key in [
        LogicalKeyboardKey.bracketLeft,
        LogicalKeyboardKey.bracketRight,
      ]) {
        await _shortcut(tester, key, main: false, alt: true);
        expect(controller.selection, const TextSelection.collapsed(offset: 0));
      }
      await _shortcut(tester, LogicalKeyboardKey.f8, main: false);
      expect(controller.selection.textInside(original), '“请等一下。”');
      await _shortcut(tester, LogicalKeyboardKey.f8, main: false, shift: true);
      expect(controller.selection.textInside(original), '“水位开始涨了。”');
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );

  testWidgets('dialogue is opt-in, navigable and remembers manual speakers', (
    tester,
  ) async {
    const original = '“请等一下。”\n“水位开始涨了。”';
    late String characterId;
    final registry = await _start(
      tester,
      original,
      prepare: (registry) {
        final workspace = registry.resolve<AppWorkspaceStore>();
        final character = workspace.createCharacter();
        characterId = character.id;
        workspace.updateCharacter(characterId: character.id, name: '温舟');
      },
    );
    expect(find.byType(WorkbenchDialoguePanel), findsNothing);
    expect(
      _styledText(tester).where((span) => span.style?.backgroundColor != null),
      isEmpty,
    );

    await _shortcut(tester, LogicalKeyboardKey.keyD, shift: true);
    final panel = find.byType(WorkbenchDialoguePanel);
    expect(panel, findsOneWidget);
    expect(
      _styledText(tester).where((span) => span.style?.backgroundColor != null),
      hasLength(2),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.f8);
    await tester.pumpAndSettle();
    expect(_controller(tester).selection.textInside(original), '“请等一下。”');
    await _shortcut(
      tester,
      LogicalKeyboardKey.bracketRight,
      main: false,
      alt: true,
    );
    expect(_controller(tester).selection.textInside(original), '“水位开始涨了。”');
    await _tap(tester, find.byTooltip('指定第 2 条对白的说话人'));
    await _tap(tester, find.byKey(ValueKey('speaker-option-$characterId')));
    final speaker = registry.resolve<DialogueSpeakerStore>();
    expect(speaker.overrides.single.speakerName, '温舟');
    final saved = speaker.overrides.single;
    final workspace = registry.resolve<AppWorkspaceStore>();
    final scene = workspace.currentSceneOrNull!;
    workspace.createScene('下一场');
    await tester.pumpAndSettle();
    expect(speaker.overrides, isEmpty);
    workspace.updateCurrentScene(
      sceneId: scene.id,
      recentLocation: scene.displayLocation,
    );
    await tester.pumpAndSettle();
    expect(speaker.overrides.single.id, saved.id);
    expect(
      tester.widget<WorkbenchDialoguePanel>(panel).segments.last.speaker,
      '温舟',
    );

    await _tap(tester, find.byKey(WorkbenchShellPage.aiToolButtonKey));
    expect(panel, findsNothing);
    expect(
      _styledText(tester).where((span) => span.style?.backgroundColor != null),
      isEmpty,
    );
    await _shortcut(tester, LogicalKeyboardKey.escape, main: false);
    expect(find.byKey(WorkbenchShellPage.toolWindowKey), findsNothing);
    final selection = _controller(tester).selection;
    await _shortcut(tester, LogicalKeyboardKey.f8, main: false);
    expect(_controller(tester).selection, selection);
    await _shortcut(tester, LogicalKeyboardKey.keyD, shift: true);
    expect(panel, findsOneWidget);
    await _shortcut(tester, LogicalKeyboardKey.escape, main: false);
    expect(panel, findsNothing);
    expect(
      _styledText(tester).where((span) => span.style?.backgroundColor != null),
      isEmpty,
    );
  });

  testWidgets(
    'local proofreading underlines findings and F6 selects an issue offline',
    (tester) async {
      const original = '柳溪看了看，，仍然没有开门。塔门是蓝色。';
      final llm = FakeAppLlmClient();
      await _start(
        tester,
        original,
        llm: llm,
        prepare: (registry) {
          final workspace = registry.resolve<AppWorkspaceStore>();
          workspace.createWorldNode();
          final node = workspace.worldNodes.first;
          workspace.updateWorldNode(nodeId: node.id, ruleSummary: '塔门是红色。');
        },
      );
      await _runPaletteAction(tester, '运行本地快检（0 Token）');
      expect(_studio, findsOneWidget);
      expect(find.text('设定冲突'), findsOneWidget);
      final punctuation = find.text('重复标点');
      await tester.scrollUntilVisible(
        punctuation,
        160,
        scrollable: find.descendant(
          of: _studio,
          matching: find.byType(Scrollable),
        ),
      );
      expect(punctuation, findsOneWidget);
      expect(
        _styledText(tester).any(
          (span) =>
              span.text == '，，' &&
              span.style?.decorationStyle == TextDecorationStyle.wavy,
        ),
        isTrue,
      );
      _controller(tester).selection = const TextSelection.collapsed(offset: 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.f6);
      await tester.pumpAndSettle();
      expect(_controller(tester).selection.textInside(original), '，，');
      expect(llm.requests, isEmpty);
      expect(llm.streamRequests, isEmpty);
    },
  );

  testWidgets(
    'completing a scene queues a V2 rating and prose edits stale it',
    (tester) async {
      const original = '柳溪打开塔门。“把钥匙还给我，风太大了。”';
      final response = Completer<AppLlmChatResult>();
      final rerating = Completer<AppLlmChatResult>();
      var requests = 0;
      final llm = FakeAppLlmClient(
        responder: (_) => requests++ == 0 ? response.future : rerating.future,
      );
      final registry = await _start(tester, original, llm: llm, aiReady: true);
      final settings = registry.resolve<AppSettingsStore>();
      expect(settings.snapshot.autoChapterRatingEnabled, isTrue);

      await _shortcut(tester, LogicalKeyboardKey.keyS);
      expect(llm.requests, isEmpty);
      await _shortcut(tester, LogicalKeyboardKey.keyJ, shift: true);
      await _tap(tester, find.text('章节评分'));
      await _tap(tester, find.text('立即评分'));
      expect(find.text('后台评分中…'), findsOneWidget);
      expect(llm.requests, hasLength(1));
      expect(_controller(tester).text, original);

      final quality = cleanLiteraryQualityModelOutput();
      quality['findings'] = [
        {
          'findingId': 'opening',
          'findingClass': 'styleChoice',
          'severity': 'note',
          'axis': 'prose',
          'code': 'workbench-opening',
          'claim': '保留这处开场措辞。',
          'evidence': [
            {'startOffset': 0, 'endOffset': 2, 'localExcerpt': '柳溪'},
          ],
          'contractRefs': <String>[],
          'suggestedAction': 'acceptWithNote',
          'effectiveFunction': null,
          'expectedReturnCondition': null,
          'deviationAuthorizationRefs': <Object?>[],
        },
      ];
      response.complete(
        AppLlmChatResult.success(
          text: jsonEncode(quality),
          providerModel: 'gpt-4.1-mini',
          promptTokens: 124,
          completionTokens: 56,
          totalTokens: 180,
        ),
      );
      await tester.pumpAndSettle();
      final reports = registry.resolve<ChapterQualityReportStore>();
      expect(reports.latestReport!.status, QualityReportStatus.ready);
      expect(find.text('评分完成'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(7));
      final footer = find.text('模型：gpt-4.1-mini · Token：180（输入 124 / 输出 56）');
      await tester.scrollUntilVisible(
        footer,
        160,
        scrollable: find.descendant(
          of: _studio,
          matching: find.byType(Scrollable),
        ),
      );
      expect(footer, findsOneWidget);
      expect(
        _styledText(tester).any(
          (span) =>
              span.text == '柳溪' &&
              span.style?.decorationStyle == TextDecorationStyle.wavy,
        ),
        isTrue,
      );
      await _tap(tester, find.text('保留这处开场措辞。'));
      expect(_controller(tester).selection.textInside(original), '柳溪');

      final workspace = registry.resolve<AppWorkspaceStore>();
      final scene = workspace.currentSceneOrNull!;
      workspace.createScene('评分后下一场');
      await tester.pumpAndSettle();
      expect(reports.latestReport, isNull);
      workspace.updateCurrentScene(
        sceneId: scene.id,
        recentLocation: scene.displayLocation,
      );
      await tester.pumpAndSettle();
      expect(reports.latestReport!.status, QualityReportStatus.ready);
      await _tap(tester, find.text('章节评分'));

      await tester.enterText(_field, '$original 她关上了门。');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(reports.latestReport!.status, QualityReportStatus.stale);
      expect(find.text('正文已更新，报告待重评'), findsOneWidget);
      expect(
        _styledText(tester).where(
          (span) => span.style?.decorationStyle == TextDecorationStyle.wavy,
        ),
        isNotEmpty,
      );

      const edited = '昨$original';
      await tester.enterText(_field, edited);
      await _tap(tester, find.text('重新评分'));
      expect(find.text('后台评分中…'), findsOneWidget);
      expect(llm.requests, hasLength(2));
      expect(find.byType(LinearProgressIndicator), findsNWidgets(7));
      final rate = find.widgetWithText(FilledButton, '重新评分');
      expect(tester.widget<FilledButton>(rate).onPressed, isNull);
      expect(
        _styledText(tester).any(
          (span) =>
              span.text == '柳溪' &&
              span.style?.decorationStyle == TextDecorationStyle.wavy,
        ),
        isTrue,
      );
      final finding = find.text('保留这处开场措辞。');
      await tester.scrollUntilVisible(
        finding,
        160,
        scrollable: find.descendant(
          of: _studio,
          matching: find.byType(Scrollable),
        ),
      );
      await _tap(tester, finding);
      expect(_controller(tester).selection.baseOffset, 1);
      expect(_controller(tester).selection.textInside(edited), '柳溪');
      rerating.complete(
        const AppLlmChatResult.failure(
          failureKind: AppLlmFailureKind.unauthorized,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('评分失败'), findsOneWidget);
      await tester.enterText(_field, '  ');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(rate).onPressed, isNull);
    },
  );

  testWidgets(
    'point-in-time context, hover and quiet foreshadowing use stored story data',
    (tester) async {
      const original = '温舟看到船票上的记号，沿台阶走下去。';
      await _start(
        tester,
        original,
        prepare: (registry) async {
          final workspace = registry.resolve<AppWorkspaceStore>();
          workspace.createScene('旧码头');
          final earlier = workspace.currentSceneOrNull!;
          workspace.createScene('回到港口');
          workspace.createScene('尚未发生');
          final future = workspace.currentSceneOrNull!;
          final target = workspace.scenes.singleWhere(
            (scene) => scene.title == '回到港口',
          );
          workspace.updateCurrentScene(
            sceneId: target.id,
            recentLocation: target.displayLocation,
          );
          final character = workspace.createCharacter();
          workspace.updateCharacter(
            characterId: character.id,
            name: '温舟',
            summary: '港口的信使',
          );
          final settings = registry.resolve<AppSettingsStore>();
          await settings.setHoverCardRequiresAlt(true);
          final arc = registry.resolve<StoryArcStore>();
          await arc.ready;
          arc.updateArcState(
            NarrativeArcState(
              pendingForeshadowing: [
                Foreshadowing(
                  id: 'ticket',
                  hint: '船票上的记号',
                  plantedInScene: earlier.id,
                ),
                Foreshadowing(
                  id: 'future',
                  hint: '未来的密信',
                  plantedInScene: future.id,
                ),
              ],
            ),
          );
        },
      );

      expect(find.byType(WorkbenchForeshadowingHintBanner), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      await _shortcut(tester, LogicalKeyboardKey.keyP, shift: true);
      final drawer = find.byType(WorkbenchStoryContextDrawer);
      expect(drawer, findsOneWidget);
      await _tap(tester, find.text('伏笔追踪'));
      expect(find.text('船票上的记号'), findsOneWidget);
      expect(find.text('未来的密信'), findsNothing);
      await _tap(tester, find.text('人物与设定'));
      expect(
        find.descendant(of: drawer, matching: find.text('温舟')),
        findsOneWidget,
      );
      await _tap(tester, find.byTooltip('关闭故事上下文'));
      await _tap(tester, find.text('查看'));
      expect(
        find.descendant(of: drawer, matching: find.text('船票上的记号')),
        findsOneWidget,
      );
      await _tap(tester, find.byTooltip('关闭故事上下文'));

      await _tap(tester, find.byTooltip('关闭伏笔提示'));
      expect(find.byType(WorkbenchForeshadowingHintBanner), findsNothing);
      await tester.enterText(
        _field,
        [original, ...List.filled(40, '海面无风。')].join('\n'),
      );
      await tester.pump(const Duration(seconds: 1));
      final scroll = tester.widget<WorkbenchEditor>(_editor).scrollController;
      scroll.jumpTo(0);
      await tester.pump();
      final editor = tester.state<WorkbenchEditorState>(_editor);
      final character = editor.boundingBoxForRange(
        const TextRange(start: 0, end: 2),
      )!;
      final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await pointer.addPointer(location: character.center);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(WorkbenchEntityHoverCard), findsNothing);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await pointer.moveTo(character.centerLeft + const Offset(2, 0));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(WorkbenchEntityHoverCard), findsOneWidget);
      scroll.jumpTo(120);
      await tester.pump();
      expect(find.byType(WorkbenchEntityHoverCard), findsNothing);
      scroll.jumpTo(0);
      await tester.pump();
      await pointer.moveTo(character.center);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(WorkbenchEntityHoverCard), findsOneWidget);
      await pointer.moveTo(tester.getCenter(find.text('查看详情')));
      await tester.pump(const Duration(milliseconds: 300));
      await _tap(tester, find.text('查看详情'));
      expect(
        find.descendant(of: drawer, matching: find.text('温舟')),
        findsOneWidget,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await pointer.removePointer();
      await _tap(tester, find.byTooltip('关闭故事上下文'));

      await tester.enterText(_field, '$original 她把船票收好。');
      await tester.pumpAndSettle();
      expect(find.byType(WorkbenchForeshadowingHintBanner), findsNothing);
      for (final label in [
        '切换对白模式',
        '打开审校与章节评分',
        '运行本地快检（0 Token）',
        '打开故事上下文',
        '账号与免费 AI 登录',
        'AI 连接与模型设置',
      ]) {
        await _shortcut(tester, LogicalKeyboardKey.keyK);
        await tester.enterText(_paletteSearch(), label);
        await tester.pumpAndSettle();
        expect(
          find
              .text(label, findRichText: false)
              .evaluate()
              .where((element) => element.widget is Text),
          hasLength(1),
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'restoring a snapshot protects the current draft and persists it',
    (tester) async {
      final versionStorage = InMemoryAppVersionStorage();
      const currentText = '新句子。';
      final registry = await _start(
        tester,
        currentText,
        prepare: (registry) {
          registry.registerFactory<AppVersionStore>(
            (r) => AppVersionStore(
              storage: versionStorage,
              workspaceStore: r.resolve<AppWorkspaceStore>(),
              eventBus: r.resolve<AppEventBus>(),
            ),
          );
        },
      );
      final versions = registry.resolve<AppVersionStore>();
      final draft = registry.resolve<AppDraftStore>();
      versions.importJson({
        'entries': [
          const VersionEntry(
            label: '第一稿',
            content: '旧词',
            kind: VersionSnapshotKind.manual,
          ).toJson(),
        ],
      });
      await tester.pumpAndSettle();

      await _tap(tester, find.byKey(WorkbenchShellPage.openVersionsButtonKey));
      expect(find.text('版本恢复点'), findsOneWidget);
      expect(find.text('第一稿'), findsOneWidget);

      await _tap(tester, find.text('恢复'));

      expect(_controller(tester).text, '旧词');
      expect(draft.snapshot.text, '旧词');
      expect(versions.entries, hasLength(2));
      final protected = versions.entries.first;
      expect(protected.label, '恢复前保护');
      expect(protected.kind, VersionSnapshotKind.restore);
      expect(protected.content, currentText);
      final saved = await versionStorage.load(
        projectId: versions.activeProjectId,
      );
      expect((saved!['entries'] as List).first, protected.toJson());
    },
  );

  testWidgets(
    'quick settings identifies the active AI connection in dark theme',
    (tester) async {
      final registry = await _start(tester, '港口的夜色。', theme: AppTheme.dark());
      final settings = registry.resolve<AppSettingsStore>();
      await _shortcut(tester, LogicalKeyboardKey.comma, shift: true);
      expect(
        find.text(
          '${settings.snapshot.providerName} · ${settings.snapshot.model}',
        ),
        findsOneWidget,
      );

      await settings.setAiConnectionMode(AiConnectionMode.acp);
      await settings.updateAcpSettings(model: 'fixture-agy');
      await tester.pumpAndSettle();
      expect(find.text('AGY · fixture-agy'), findsOneWidget);

      await settings.setAiConnectionMode(AiConnectionMode.n0velAccountFree);
      await tester.pumpAndSettle();
      expect(find.text('n0vel 免费账号'), findsOneWidget);

      await _shortcut(tester, LogicalKeyboardKey.keyJ, shift: true);
      await _tap(tester, find.text('章节评分'));
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '立即评分'))
            .onPressed,
        isNull,
      );
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );

  testWidgets('opening a scene places the caret at the beginning', (
    tester,
  ) async {
    await _start(tester, '柳溪松开旧门。');
    final selection = _controller(tester).selection;
    expect(selection.isCollapsed, isTrue);
    expect(selection.baseOffset, 0);
  });

  testWidgets('selection menu runs inline AI with multi-agent disabled', (
    tester,
  ) async {
    const original = '柳溪松开旧门。';
    final llm = FakeAppLlmClient(
      responder: (_) => const AppLlmChatResult.success(text: '铁门'),
    );
    await _start(tester, original, llm: llm, aiReady: true);
    _controller(tester).selection = const TextSelection(
      baseOffset: 4,
      extentOffset: 6,
    );
    final editor = tester.state<WorkbenchEditorState>(_editor);
    final bounds = editor.boundingBoxForRange(
      const TextRange(start: 4, end: 6),
    )!;
    final mouse = await tester.startGesture(
      bounds.center,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.text('复制'), findsOneWidget);
    expect(find.text('快速标注'), findsOneWidget);
    expect(find.text('AI 润色'), findsNothing);
    await _tap(tester, find.text('带入 AI 对话讨论'));
    final promptField = tester.widget<TextField>(
      find.byKey(WorkbenchShellPage.aiPromptFieldKey),
    );
    expect(promptField.controller!.text, contains('旧门'));
    expect(_controller(tester).text, original);
  });

  testWidgets(
    'studio rail exposes V2 tools and docked right pane does not overlap prose',
    (tester) async {
      await _start(tester, '港口的夜色很静。');

      expect(find.byTooltip('返回书架'), findsOneWidget);
      expect(find.byTooltip('AI 对话'), findsOneWidget);
      expect(find.byTooltip('标注与批量修改'), findsOneWidget);
      expect(find.byTooltip('对白模式'), findsOneWidget);
      expect(find.byTooltip('故事上下文'), findsOneWidget);
      expect(find.byTooltip('快速检查'), findsOneWidget);
      expect(find.text('对话'), findsOneWidget);
      expect(find.text('批改'), findsOneWidget);
      expect(find.text('作品资料'), findsNothing);
      expect(find.text('大纲'), findsNothing);

      await tester.tap(find.byKey(WorkbenchShellPage.aiToolButtonKey));
      await tester.pumpAndSettle();

      final editorRect = tester.getRect(
        find.byKey(WorkbenchShellPage.editorPaneKey),
      );
      final rightRect = tester.getRect(
        find.byKey(WorkbenchShellPage.toolWindowKey),
      );
      expect(editorRect.right, lessThanOrEqualTo(rightRect.left + 0.5));

      await tester.tap(find.byKey(WorkbenchShellPage.chapterListToggleKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      final midLeftX = tester
          .getTopLeft(find.byKey(WorkbenchShellPage.menuDrawerPanelKey))
          .dx;
      expect(midLeftX, lessThan(0));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byKey(WorkbenchShellPage.menuDrawerPanelKey)).dx,
        moreOrLessEquals(0, epsilon: 0.5),
      );

      await tester.tap(find.byTooltip('关闭章节抽屉'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(find.text('正文章节'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('正文章节'), findsNothing);

      await tester.tap(find.byTooltip('标注与批量修改'));
      await tester.pumpAndSettle();
      expect(find.byKey(WorkbenchShellPage.toolWindowKey), findsOneWidget);
    },
  );
}

Future<ServiceRegistry> _start(
  WidgetTester tester,
  String prose, {
  FakeAppLlmClient? llm,
  bool aiReady = false,
  ThemeData? theme,
  FutureOr<void> Function(ServiceRegistry)? prepare,
}) async {
  final registry = createTestRegistry(llmClient: llm);
  addTearDown(registry.disposeAll);
  final workspace = registry.resolve<AppWorkspaceStore>();
  workspace.createProject(projectName: '工作台集成测试');
  workspace.createScene('工作台测试正文');
  if (aiReady) {
    final settings = registry.resolve<AppSettingsStore>();
    await settings.save(
      providerName: '测试模型',
      baseUrl: 'https://example.test/v1',
      model: 'gpt-4.1-mini',
      apiKey: 'fixture-key',
    );
    expect(settings.hasAnyReadyConfiguration, isTrue);
  }
  await prepare?.call(registry);
  final draft = registry.resolve<AppDraftStore>();
  await draft.updateTextAndPersist(prose);
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [serviceRegistryProvider.overrideWithValue(registry)],
      child: MaterialApp(
        theme: theme ?? AppTheme.light(),
        home: const WorkbenchShellPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return registry;
}

WorkbenchTextEditingController _controller(WidgetTester tester) =>
    tester.widget<WorkbenchEditor>(_editor).controller;

List<TextSpan> _styledText(WidgetTester tester) {
  final controller = _controller(tester);
  final span = controller.buildTextSpan(
    context: tester.element(_field),
    withComposing: false,
  );
  return span.children?.whereType<TextSpan>().toList() ?? [span];
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _paletteSearch() => find.descendant(
  of: find.byType(WorkbenchCommandPalette),
  matching: find.byType(TextField),
);

Future<void> _runPaletteAction(WidgetTester tester, String label) async {
  await _shortcut(tester, LogicalKeyboardKey.keyK);
  await tester.enterText(_paletteSearch(), label);
  await tester.pumpAndSettle();
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
}

Future<void> _shortcut(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool main = true,
  bool shift = false,
  bool alt = false,
}) async {
  final modifiers = [
    if (main)
      defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft,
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
  await tester.pumpAndSettle();
}

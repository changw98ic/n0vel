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
import 'package:novel_writer/features/workbench/domain/publishing_platform_rubric.dart';
import 'package:novel_writer/features/workbench/domain/quick_mark_models.dart';
import 'package:novel_writer/features/workbench/domain/review_anchor.dart';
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
      await _tap(tester, find.widgetWithText(FilledButton, '添加标注'));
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
      await _tap(tester, find.widgetWithText(FilledButton, '添加标注'));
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
      expect(protectedAtWrite.single.label, 'AI 批量修订前快照');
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
    'partial batch revision acceptance keeps drafting status and skips rating',
    (tester) async {
      const original = '柳溪推开旧门。沈渡扶住椅背。';
      final llm = FakeAppLlmClient(
        responder: (_) => const AppLlmChatResult.success(text: '铁门'),
      );
      final registry = await _start(tester, original, llm: llm, aiReady: true);
      final marks = registry.resolve<QuickMarkStore>();
      final workspace = registry.resolve<AppWorkspaceStore>();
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
      await tester.pumpAndSettle();
      expect(_controller(tester).text, '柳溪推开铁门。沈渡扶住椅背。');
      expect(marks.annotations.map((mark) => mark.status), [
        QuickMarkStatus.resolved,
        QuickMarkStatus.open,
      ]);
      expect(
        workspace.currentSceneOrNull!.writingStatus,
        SceneWritingStatus.drafting,
      );
      expect(llm.requests, hasLength(2));
    },
  );

  testWidgets(
    'accepted batch revision records final text and restored original relation',
    (tester) async {
      const original = '柳溪推开旧门。沈渡扶住椅背。';
      const revised = '柳溪推开铁门。沈渡扶住椅背。';
      final llm = FakeAppLlmClient(
        responder: (_) => const AppLlmChatResult.success(text: '铁门'),
      );
      final registry = await _start(tester, original, llm: llm, aiReady: true);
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
      await tester.pumpAndSettle();
      expect(_controller(tester).text, revised);
      final first = marks.annotations.first;
      final second = marks.annotations.last;
      expect(first.status, QuickMarkStatus.resolved);
      expect(first.anchor.quotedText, '旧门');
      expect(first.anchor.finalQuotedText, '铁门');
      expect(first.anchor.matchState, AnchorMatchState.reanchored);
      expect(
        revised.substring(
          first.anchor.effectiveStart!,
          first.anchor.effectiveEnd!,
        ),
        '铁门',
      );
      expect(second.status, QuickMarkStatus.open);
      expect(
        revised.substring(
          second.anchor.effectiveStart!,
          second.anchor.effectiveEnd!,
        ),
        '椅背',
      );
      expect(find.text('锚点需修复'), findsNothing);
      expect(find.text('旧门'), findsOneWidget);
      expect(find.text('最终文字'), findsOneWidget);
      expect(find.text('铁门'), findsOneWidget);

      await _openVersionsDrawer(tester);
      expect(find.text('版本快照'), findsOneWidget);
      await _restoreSnapshotLabeled(tester, 'AI 批量修订前快照');
      expect(_controller(tester).text, original);
      expect(marks.annotations.first.anchor.matchState, AnchorMatchState.exact);
      expect(marks.annotations.first.anchor.quotedText, '旧门');
      expect(marks.annotations.first.anchor.finalQuotedText, '铁门');
      expect(
        original.substring(
          marks.annotations.first.anchor.effectiveStart!,
          marks.annotations.first.anchor.effectiveEnd!,
        ),
        '旧门',
      );
      if (find.text('版本快照').evaluate().isNotEmpty) {
        await _tap(tester, find.byTooltip('关闭版本快照'));
      }
      await _shortcut(tester, LogicalKeyboardKey.keyJ, shift: true);
      expect(find.text('最终文字'), findsOneWidget);
      expect(find.text('锚点需修复'), findsNothing);

      await _openVersionsDrawer(tester);
      await _restoreSnapshotLabeled(tester, 'AI 接受变更');
      expect(_controller(tester).text, revised);
      expect(
        revised.substring(
          marks.annotations.first.anchor.effectiveStart!,
          marks.annotations.first.anchor.effectiveEnd!,
        ),
        '铁门',
      );
      expect(marks.annotations.first.anchor.finalQuotedText, '铁门');
    },
  );

  testWidgets(
    'accepted adjacent revisions keep duplicate final text located while drafting',
    (tester) async {
      const leftOld = '前一句旧话又长又拖沓。';
      const centerOld = '中句旧话又长又拖沓。';
      const rightOld = '后一句旧话又长又拖沓。';
      const leftFinal = '他把门轻轻带上。';
      const centerFinal = '她低头收好钥匙。';
      const rightFinal = '窗外忽然下起雨。';
      const original =
          '甲说：“$leftOld”乙说：“$centerOld”丙说：“$rightOld”'
          '远处有人说：“$centerFinal”';
      const revised =
          '甲说：“$leftFinal”乙说：“$centerFinal”丙说：“$rightFinal”'
          '远处有人说：“$centerFinal”';
      final suggestions = [leftFinal, centerFinal, rightFinal];
      var requests = 0;
      final llm = FakeAppLlmClient(
        responder: (_) => AppLlmChatResult.success(
          text: suggestions[requests++ % suggestions.length],
        ),
      );
      final registry = await _start(tester, original, llm: llm, aiReady: true);
      final marks = registry.resolve<QuickMarkStore>();
      for (final (quote, note) in [
        (leftOld, '左'),
        (centerOld, '中'),
        (rightOld, '右'),
      ]) {
        final start = original.indexOf(quote);
        await marks.addAnnotation(
          category: QuickMarkCategory.custom,
          documentText: original,
          startOffset: start,
          endOffset: start + quote.length,
          note: note,
        );
      }
      await _shortcut(tester, LogicalKeyboardKey.keyJ, shift: true);
      await _tap(tester, find.text('全选待处理'));
      await _tap(tester, find.text('AI 批量修订'));
      await _tap(tester, find.text('接受变更'));
      await tester.pumpAndSettle();
      expect(llm.requests, hasLength(3));
      expect(_controller(tester).text, revised);
      final center = marks.annotations.singleWhere((mark) => mark.note == '中');
      expect(center.anchor.finalQuotedText, centerFinal);

      const updated = '$revised\n尾声。';
      await tester.enterText(_field, updated);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      final moved = marks.annotations.singleWhere((mark) => mark.note == '中');
      expect(moved.status, QuickMarkStatus.resolved);
      expect(moved.anchor.matchState, AnchorMatchState.reanchored);
      final expectedStart = updated.indexOf(centerFinal);
      expect(moved.anchor.effectiveStart, expectedStart);
      expect(
        updated.substring(
          moved.anchor.effectiveStart!,
          moved.anchor.effectiveEnd!,
        ),
        centerFinal,
      );
      expect(
        moved.anchor.effectiveStart,
        isNot(updated.lastIndexOf(centerFinal)),
      );

      await _openVersionsDrawer(tester);
      await _restoreSnapshotLabeled(tester, 'AI 批量修订前快照');
      expect(_controller(tester).text, original);
      if (find.text('版本快照').evaluate().isNotEmpty) {
        await _tap(tester, find.byTooltip('关闭版本快照'));
      }
      const restoredText = '$original\n尾声。';
      await tester.enterText(_field, restoredText);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      final restored = marks.annotations.singleWhere(
        (mark) => mark.note == '中',
      );
      expect(restored.status, QuickMarkStatus.resolved);
      expect(restored.anchor.finalQuotedText, centerFinal);
      expect(restored.anchor.resolvedQuotedText, isNull);
      final originalStart = restoredText.indexOf(centerOld);
      expect(restored.anchor.effectiveStart, originalStart);
      expect(
        restoredText.substring(
          restored.anchor.effectiveStart!,
          restored.anchor.effectiveEnd!,
        ),
        centerOld,
      );
    },
  );

  testWidgets(
    'full batch revision acceptance keeps drafting status and skips rating',
    (tester) async {
      const original = '柳溪推开旧门。沈渡扶住椅背。';
      var calls = 0;
      final llm = FakeAppLlmClient(
        responder: (_) =>
            AppLlmChatResult.success(text: calls++ == 0 ? '铁门' : '栏杆'),
      );
      final registry = await _start(tester, original, llm: llm, aiReady: true);
      final marks = registry.resolve<QuickMarkStore>();
      final workspace = registry.resolve<AppWorkspaceStore>();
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
      await _tap(tester, find.text('接受变更'));
      await tester.pumpAndSettle();
      expect(_controller(tester).text, '柳溪推开铁门。沈渡扶住栏杆。');
      expect(marks.annotations.map((mark) => mark.status), [
        QuickMarkStatus.resolved,
        QuickMarkStatus.resolved,
      ]);
      expect(
        workspace.currentSceneOrNull!.writingStatus,
        SceneWritingStatus.drafting,
      );
      expect(llm.requests, hasLength(2));
    },
  );

  testWidgets('rejecting batch revision changes no status or annotations', (
    tester,
  ) async {
    const original = '柳溪推开旧门。沈渡扶住椅背。';
    final llm = FakeAppLlmClient(
      responder: (_) => const AppLlmChatResult.success(text: '铁门'),
    );
    final registry = await _start(tester, original, llm: llm, aiReady: true);
    final marks = registry.resolve<QuickMarkStore>();
    final workspace = registry.resolve<AppWorkspaceStore>();
    final drafts = registry.resolve<AppDraftStore>();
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
    await _tap(tester, find.text('拒绝变更'));
    await tester.pumpAndSettle();
    expect(drafts.snapshot.text, original);
    expect(marks.annotations.map((mark) => mark.status), [
      QuickMarkStatus.open,
      QuickMarkStatus.open,
    ]);
    expect(
      workspace.currentSceneOrNull!.writingStatus,
      SceneWritingStatus.drafting,
    );
    expect(llm.requests, hasLength(2));
  });

  testWidgets('batch revision acceptance leaves completed chapters completed', (
    tester,
  ) async {
    const original = '柳溪推开旧门。沈渡扶住椅背。';
    final llm = FakeAppLlmClient(
      responder: (_) => const AppLlmChatResult.success(text: '铁门'),
    );
    final registry = await _start(tester, original, llm: llm, aiReady: true);
    final marks = registry.resolve<QuickMarkStore>();
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.updateSceneWritingStatus(
      sceneId: workspace.currentSceneOrNull!.id,
      status: SceneWritingStatus.completed,
    );
    final start = original.indexOf('旧门');
    await marks.addAnnotation(
      category: QuickMarkCategory.typo,
      documentText: original,
      startOffset: start,
      endOffset: start + '旧门'.length,
    );
    await _shortcut(tester, LogicalKeyboardKey.keyJ, shift: true);
    await _tap(tester, find.text('全选待处理'));
    await _tap(tester, find.text('AI 批量修订'));
    await _tap(tester, find.text('接受变更'));
    await tester.pumpAndSettle();
    expect(_controller(tester).text, '柳溪推开铁门。沈渡扶住椅背。');
    expect(
      workspace.currentSceneOrNull!.writingStatus,
      SceneWritingStatus.completed,
    );
    expect(marks.annotations.single.status, QuickMarkStatus.resolved);
    expect(llm.requests, hasLength(1));
  });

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
        expect(find.widgetWithText(FilledButton, '添加标注'), findsOneWidget);
        await _tap(tester, find.text('剧情逻辑问题'));
        await _tap(tester, find.widgetWithText(FilledButton, '添加标注'));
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
    expect(find.widgetWithText(FilledButton, '添加标注'), findsOneWidget);
    await _tap(tester, find.text('错别字'));
    await _tap(tester, find.widgetWithText(FilledButton, '添加标注'));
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
      final tokenDetails = find.text('模型与 Token');
      await tester.scrollUntilVisible(
        tokenDetails,
        160,
        scrollable: find.descendant(
          of: _studio,
          matching: find.byType(Scrollable),
        ),
      );
      await _tap(tester, tokenDetails);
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
        '打开批改',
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

      await _openVersionsDrawer(tester);
      expect(find.text('版本快照'), findsOneWidget);
      expect(find.text('第一稿'), findsOneWidget);

      await _tap(tester, find.text('恢复到此版本'));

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

  testWidgets(
    'selection after the first 4000 characters stays complete in AI chat',
    (tester) async {
      final filler = List.filled(520, '风从站台尽头吹来。').join();
      final passagePrefix = List.generate(
        30,
        (index) => '她第${index + 1}次看向站台时钟。',
      ).join();
      const tail = '最后她低声问：“你今晚能赶上末班车吗？”';
      final prose = '$filler$passagePrefix$tail';
      final selectionStart = prose.indexOf(passagePrefix);
      expect(selectionStart, greaterThan(4000));
      final llm = FakeAppLlmClient(
        responder: (_) => const AppLlmChatResult.success(text: '可以赶上末班车。'),
      );
      await _start(tester, prose, llm: llm, aiReady: true);
      final controller = _controller(tester);
      controller.selection = TextSelection(
        baseOffset: selectionStart,
        extentOffset: prose.length,
      );
      final editor = tester.state<WorkbenchEditorState>(_editor);
      unawaited(editor.scrollToOffset(selectionStart));
      await tester.pumpAndSettle();
      final bounds = editor.boundingBoxForRange(
        TextRange(start: selectionStart, end: selectionStart + 2),
      )!;
      final mouse = await tester.startGesture(
        bounds.center,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await mouse.up();
      await tester.pumpAndSettle();
      await _tap(tester, find.text('带入 AI 对话讨论'));
      final promptField = tester.widget<TextField>(
        find.byKey(WorkbenchShellPage.aiPromptFieldKey),
      );
      final promptText = promptField.controller!.text;
      expect(promptText.length, greaterThan(200));
      expect(promptText, contains(passagePrefix));
      expect(promptText, contains(tail));
      final sendButton = find.byKey(WorkbenchShellPage.aiGenerateButtonKey);
      await tester.ensureVisible(sendButton);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(sendButton).onPressed, isNotNull);
      await _tap(tester, sendButton);
      expect(llm.requests, hasLength(1));
      final sent = llm.requests.single.messages
          .map((message) => message.content)
          .join('\n');
      expect(sent, contains(passagePrefix));
      expect(sent, contains(tail));
      expect(_controller(tester).text, prose);
    },
  );

  testWidgets('chapter rating sends only facts relevant to the current scene', (
    tester,
  ) async {
    const prose = '柳溪站在站台边，末班车还没来。她低声说：“今晚要赶末班车。”';
    late String outlineId;
    late String unrelatedCharacterId;
    final unrelatedOutlineIds = <String>[];
    final llm = FakeAppLlmClient(
      responder: (_) {
        final output = cleanLiteraryQualityModelOutput();
        output['findings'] = [
          {
            'findingId': 'f-scene-fact',
            'findingClass': 'styleChoice',
            'severity': 'note',
            'axis': 'prose',
            'code': 'workbench-test-note',
            'claim': '核对站台事实。',
            'evidence': [
              {'startOffset': 0, 'endOffset': 2, 'localExcerpt': '柳溪'},
            ],
            'contractRefs': ['worldFact:$outlineId:0'],
            'suggestedAction': 'acceptWithNote',
            'effectiveFunction': null,
            'expectedReturnCondition': null,
            'deviationAuthorizationRefs': <Object?>[],
          },
        ];
        return AppLlmChatResult.success(text: jsonEncode(output));
      },
    );
    final registry = await _start(
      tester,
      prose,
      llm: llm,
      aiReady: true,
      prepare: (registry) {
        final workspace = registry.resolve<AppWorkspaceStore>();
        final scene = workspace.currentSceneOrNull!;
        final linked = workspace.createCharacter(
          name: '柳溪',
          summary: '柳溪是站台值班员。',
        );
        workspace.setCharacterSceneLinked(
          characterId: linked.id,
          sceneId: scene.id,
          linked: true,
        );
        final unrelatedCharacter = workspace.createCharacter(
          name: '无关角色',
          summary: '无关人物远期设定标记。',
        );
        unrelatedCharacterId = unrelatedCharacter.id;
        final outline = workspace.createWorldNode(
          title: '第 16 章 细纲',
          type: '细纲',
          summary: '柳溪在站台等末班车。',
        );
        outlineId = outline!.id;
        workspace.setPinnedOutlineNodeId(sceneId: scene.id, nodeId: outlineId);
        for (var index = 0; index < 120; index++) {
          final created = workspace.createWorldNode(
            title: '第 ${index + 17} 章 细纲',
            type: '细纲',
            summary: '远期细纲无关标记 ${index + 1}。',
          );
          unrelatedOutlineIds.add(created!.id);
        }
      },
    );
    await _shortcut(tester, LogicalKeyboardKey.keyJ, shift: true);
    await _tap(tester, find.text('章节评分'));
    await tester.ensureVisible(
      find.byKey(const ValueKey('platform-track-tomato')),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const ValueKey('platform-track-tomato')));
    await tester.ensureVisible(find.text('立即评分'));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('立即评分'));
    final store = registry.resolve<ChapterQualityReportStore>();
    for (var attempt = 0; attempt < 100; attempt++) {
      final status = store
          .latestReportForTrack(PublishingPlatformTrack.tomato)
          ?.status;
      if (status == QualityReportStatus.ready ||
          status == QualityReportStatus.failed) {
        break;
      }
      await tester.pump();
    }
    final report = store.latestReportForTrack(PublishingPlatformTrack.tomato);
    expect(report?.status, QualityReportStatus.ready);
    expect(report!.layeredResult!.findings.single.contractRefs, [
      'worldFact:$outlineId:0',
    ]);
    expect(llm.requests, hasLength(1));
    final prompt = llm.requests.single.messages
        .map((message) => message.content)
        .join('\n');
    const marker = '严格按 system 指定的闭合 JSON 契约返回结果：\n';
    final jsonStart = prompt.indexOf(marker);
    expect(jsonStart, greaterThanOrEqualTo(0));
    final inputJson =
        jsonDecode(prompt.substring(jsonStart + marker.length)) as Map;
    final allowlist = (inputJson['contractRefAllowlist'] as List)
        .cast<String>();
    final narrative = inputJson['narrativeContext'] as Map;
    final requiredFactRefs = (narrative['requiredFactRefs'] as List)
        .cast<String>();
    expect(inputJson['prose'], prose);
    expect(requiredFactRefs, contains('worldFact:$outlineId:0'));
    expect(
      requiredFactRefs,
      isNot(contains('characterProfile:$unrelatedCharacterId:0')),
    );
    for (final id in unrelatedOutlineIds) {
      expect(requiredFactRefs, isNot(contains('worldFact:$id:0')));
      expect(allowlist, isNot(contains('worldFact:$id:0')));
    }
    expect(allowlist.length, lessThan(40));
    expect(requiredFactRefs.length, lessThan(40));
    expect(prompt, isNot(contains('无关人物远期设定标记')));
    expect(prompt, isNot(contains('远期细纲无关标记')));
  });

  testWidgets(
    'batch revision failure keeps prose and pending marks unchanged',
    (tester) async {
      const original = '柳溪推开旧门。沈渡扶住椅背。';
      var requests = 0;
      const detail =
          'exceed_context_size_error: request (18000 tokens) exceeds the '
          'available context size (16384 tokens)';
      final llm = FakeAppLlmClient(
        responder: (_) => requests++ == 0
            ? const AppLlmChatResult.success(text: '铁门')
            : const AppLlmChatResult.failure(
                failureKind: AppLlmFailureKind.server,
                statusCode: 400,
                detail: detail,
              ),
      );
      final registry = await _start(tester, original, llm: llm, aiReady: true);
      final marks = registry.resolve<QuickMarkStore>();
      final draft = registry.resolve<AppDraftStore>();
      final versions = registry.resolve<AppVersionStore>();
      await marks.addAnnotation(
        category: QuickMarkCategory.typo,
        documentText: original,
        startOffset: 4,
        endOffset: 6,
        note: '误写',
      );
      await marks.addAnnotation(
        category: QuickMarkCategory.unnaturalExpression,
        documentText: original,
        startOffset: original.indexOf('沈渡'),
        endOffset: original.length,
        note: '表达生硬',
      );
      await tester.pumpAndSettle();
      await _shortcut(tester, LogicalKeyboardKey.keyJ, shift: true);
      expect(find.text('待处理 2 · 已解决 0'), findsOneWidget);
      await _tap(tester, find.text('全选待处理'));
      await _tap(tester, find.text('AI 批量修订'));
      expect(find.byType(WorkbenchAiReviewDialog), findsNothing);
      expect(find.textContaining('批量修订失败'), findsOneWidget);
      expect(llm.requests, hasLength(2));
      expect(_controller(tester).text, original);
      expect(draft.snapshot.text, original);
      expect(marks.openAnnotations.map((mark) => mark.anchor.quotedText), [
        '旧门',
        '沈渡扶住椅背。',
      ]);
      expect(
        marks.annotations.every((mark) => mark.status == QuickMarkStatus.open),
        isTrue,
      );
      expect(
        versions.entries.where(
          (entry) => entry.kind == VersionSnapshotKind.preAiBatch,
        ),
        isEmpty,
      );
    },
  );

  testWidgets('marking a scene completed rates it without story materials', (
    tester,
  ) async {
    const prose = '柳溪推开旧门，港口起了风。';
    final llm = FakeAppLlmClient(
      responder: (_) => AppLlmChatResult.success(
        text: jsonEncode(cleanLiteraryQualityModelOutput()),
      ),
    );
    final registry = await _start(tester, prose, llm: llm, aiReady: true);
    await _runPaletteAction(tester, '标为已精校定稿');
    final workspace = registry.resolve<AppWorkspaceStore>();
    final store = registry.resolve<ChapterQualityReportStore>();
    for (var attempt = 0; attempt < 100; attempt++) {
      final status = store.latestReport?.status;
      if (status == QualityReportStatus.ready ||
          status == QualityReportStatus.failed) {
        break;
      }
      await tester.pump();
    }
    final scene = workspace.currentSceneOrNull!;
    expect(scene.writingStatus, SceneWritingStatus.completed);
    final report = store.latestReport;
    expect(report?.status, QualityReportStatus.ready);
    expect(report?.chapterKey, scene.chapterOnlyLabel);
    expect(report?.layeredResult?.findings, isEmpty);
    expect(llm.requests, hasLength(1));
    final inputJson = _ratingInputJson(llm.requests.single);
    expect(inputJson['prose'], prose);
    final narrative = inputJson['narrativeContext'] as Map;
    final requiredFactRefs = (narrative['requiredFactRefs'] as List)
        .cast<String>();
    final allowlist = (inputJson['contractRefAllowlist'] as List)
        .cast<String>();
    expect(requiredFactRefs, isEmpty);
    expect(
      allowlist.where(
        (ref) =>
            ref.contains('worldFact:') || ref.contains('characterProfile:'),
      ),
      isEmpty,
    );
  });

  testWidgets(
    'marking a scene completed rates it with only relevant story materials',
    (tester) async {
      const prose = '柳溪站在站台边，末班车还没来。她低声说：“今晚要赶末班车。”';
      late String outlineId;
      late String unrelatedCharacterId;
      final unrelatedOutlineIds = <String>[];
      final llm = FakeAppLlmClient(
        responder: (_) {
          final output = cleanLiteraryQualityModelOutput();
          output['findings'] = [
            {
              'findingId': 'f-auto-complete',
              'findingClass': 'styleChoice',
              'severity': 'note',
              'axis': 'prose',
              'code': 'workbench-test-note',
              'claim': '核对站台事实。',
              'evidence': [
                {'startOffset': 0, 'endOffset': 2, 'localExcerpt': '柳溪'},
              ],
              'contractRefs': ['worldFact:$outlineId:0'],
              'suggestedAction': 'acceptWithNote',
              'effectiveFunction': null,
              'expectedReturnCondition': null,
              'deviationAuthorizationRefs': <Object?>[],
            },
          ];
          return AppLlmChatResult.success(text: jsonEncode(output));
        },
      );
      final registry = await _start(
        tester,
        prose,
        llm: llm,
        aiReady: true,
        prepare: (registry) {
          final workspace = registry.resolve<AppWorkspaceStore>();
          final scene = workspace.currentSceneOrNull!;
          final linked = workspace.createCharacter(
            name: '柳溪',
            summary: '柳溪是站台值班员。',
          );
          workspace.setCharacterSceneLinked(
            characterId: linked.id,
            sceneId: scene.id,
            linked: true,
          );
          final unrelatedCharacter = workspace.createCharacter(
            name: '无关角色',
            summary: '无关人物远期设定标记。',
          );
          unrelatedCharacterId = unrelatedCharacter.id;
          final outline = workspace.createWorldNode(
            title: '第 16 章 细纲',
            type: '细纲',
            summary: '柳溪在站台等末班车。',
          );
          outlineId = outline!.id;
          workspace.setPinnedOutlineNodeId(
            sceneId: scene.id,
            nodeId: outlineId,
          );
          for (var index = 0; index < 120; index++) {
            final created = workspace.createWorldNode(
              title: '第 ${index + 17} 章 细纲',
              type: '细纲',
              summary: '远期细纲无关标记 ${index + 1}。',
            );
            unrelatedOutlineIds.add(created!.id);
          }
        },
      );
      await _runPaletteAction(tester, '标为已精校定稿');
      final workspace = registry.resolve<AppWorkspaceStore>();
      final store = registry.resolve<ChapterQualityReportStore>();
      for (var attempt = 0; attempt < 100; attempt++) {
        final status = store.latestReport?.status;
        if (status == QualityReportStatus.ready ||
            status == QualityReportStatus.failed) {
          break;
        }
        await tester.pump();
      }
      final scene = workspace.currentSceneOrNull!;
      expect(scene.writingStatus, SceneWritingStatus.completed);
      final report = store.latestReport;
      expect(report?.status, QualityReportStatus.ready);
      expect(report?.chapterKey, scene.chapterOnlyLabel);
      final finding = report!.layeredResult!.findings.single;
      expect(finding.contractRefs, ['worldFact:$outlineId:0']);
      final evidence = finding.evidence.single;
      expect(evidence.localExcerpt, '柳溪');
      expect(
        prose.substring(evidence.startOffset, evidence.endOffset),
        evidence.localExcerpt,
      );
      expect(llm.requests, hasLength(1));
      final inputJson = _ratingInputJson(llm.requests.single);
      expect(inputJson['prose'], prose);
      final allowlist = (inputJson['contractRefAllowlist'] as List)
          .cast<String>();
      final narrative = inputJson['narrativeContext'] as Map;
      final requiredFactRefs = (narrative['requiredFactRefs'] as List)
          .cast<String>();
      expect(requiredFactRefs, contains('worldFact:$outlineId:0'));
      expect(
        requiredFactRefs,
        isNot(contains('characterProfile:$unrelatedCharacterId:0')),
      );
      for (final id in unrelatedOutlineIds) {
        expect(requiredFactRefs, isNot(contains('worldFact:$id:0')));
        expect(allowlist, isNot(contains('worldFact:$id:0')));
      }
      expect(allowlist.length, lessThan(40));
      expect(requiredFactRefs.length, lessThan(40));
      final prompt = llm.requests.single.messages
          .map((message) => message.content)
          .join('\n');
      expect(prompt, isNot(contains('无关人物远期设定标记')));
      expect(prompt, isNot(contains('远期细纲无关标记')));
    },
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
      expect(find.byTooltip('批改'), findsOneWidget);
      expect(find.byTooltip('故事上下文'), findsOneWidget);
      await _tap(tester, find.byTooltip('更多工具'));
      expect(find.byTooltip('对白模式'), findsOneWidget);
      expect(find.byTooltip('快速检查'), findsOneWidget);
      expect(find.text('版本快照'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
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

      await tester.tap(find.byTooltip('批改'));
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

Map<String, dynamic> _ratingInputJson(AppLlmChatRequest request) {
  final prompt = request.messages.map((message) => message.content).join('\n');
  const marker = '严格按 system 指定的闭合 JSON 契约返回结果：\n';
  final start = prompt.indexOf(marker);
  expect(start, greaterThanOrEqualTo(0));
  return jsonDecode(prompt.substring(start + marker.length))
      as Map<String, dynamic>;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _openVersionsDrawer(WidgetTester tester) async {
  await _tap(tester, find.byTooltip('更多工具'));
  await _tap(tester, find.byKey(WorkbenchShellPage.openVersionsButtonKey));
}

Future<void> _restoreSnapshotLabeled(WidgetTester tester, String label) async {
  final ancestors = find.ancestor(
    of: find.text(label),
    matching: find.byType(Column),
  );
  for (final element in ancestors.evaluate()) {
    final button = find.descendant(
      of: find.byElementPredicate((candidate) => candidate == element),
      matching: find.text('恢复到此版本'),
    );
    if (button.evaluate().isNotEmpty) {
      await _tap(tester, button.first);
      return;
    }
  }
  fail('Restore button not found for $label');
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

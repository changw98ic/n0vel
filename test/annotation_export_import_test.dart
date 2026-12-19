import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/import_export/data/external_document_importer.dart';
import 'package:novel_writer/features/import_export/data/markdown_zip_exporter.dart';
import 'package:novel_writer/features/import_export/presentation/annotation_placement_dialog.dart';
import 'package:novel_writer/features/workbench/data/quick_mark_store.dart';
import 'package:novel_writer/features/workbench/domain/quick_mark_models.dart';
import 'package:novel_writer/features/workbench/domain/review_anchor.dart';

import 'test_support/test_registry.dart';

const _quote = '知道了。';
const _initialText =
    '甲站在门口，低声说：“知道了。”屋外的雨越下越大，檐角不断滴水。\n\n'
    '乙坐在桌旁，抬头回答：“知道了。”火光轻轻晃动。';
const _prependedParagraph = '夜色渐深，远处传来三声钟响，院门被风吹得轻轻发响。\n\n';

void main() {
  test(
    'exports the relocated offset of a duplicate sentence after prepending text',
    () async {
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_anno_reloc_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '批注定位');
      workspace.createScene('第一章 对白', chapterLabel: '第 1 章');
      final quickMarks = registry.resolve<QuickMarkStore>();
      await draft.updateTextAndPersist(_initialText);
      final initialStart = _initialText.lastIndexOf(_quote);
      await quickMarks.addAnnotation(
        category: QuickMarkCategory.custom,
        documentText: _initialText,
        startOffset: initialStart,
        endOffset: initialStart + _quote.length,
        note: '指的是乙的回答',
      );

      const updatedText = '$_prependedParagraph$_initialText';
      final expectedStart = updatedText.lastIndexOf(_quote);
      await draft.updateTextAndPersist(updatedText);
      quickMarks.relocateForText(updatedText);
      expect(
        quickMarks.annotations.single.anchor.matchState,
        AnchorMatchState.reanchored,
      );
      expect(
        quickMarks.annotations.single.anchor.effectiveStart,
        expectedStart,
      );

      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
        quickMarkStore: quickMarks,
      );
      final plan = await prepareExternalImportFromPaths([exported.zipPath]);
      final record = plan.annotationScenes.single.annotations.single;
      expect(record.quotedText, _quote);
      expect(record.startOffset, expectedStart);
      expect(record.endOffset, expectedStart + _quote.length);
      expect(record.offsetReliable, isTrue);
      expect(findAmbiguousAnnotationPlacements(plan), isEmpty);

      final targetRegistry = createTestRegistry();
      addTearDown(targetRegistry.disposeAll);
      final targetWorkspace = targetRegistry.resolve<AppWorkspaceStore>();
      final targetDraft = targetRegistry.resolve<AppDraftStore>();
      final targetQuickMarks = targetRegistry.resolve<QuickMarkStore>();
      final imported = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: targetWorkspace,
        draftStore: targetDraft,
        quickMarkStore: targetQuickMarks,
      );
      expect(imported.annotationCount, 1);
      expect(imported.skippedAnnotationCount, 0);
      final scene = targetWorkspace.scenes.single;
      final annotations = targetQuickMarks.annotationsForScene(
        '${imported.project.id}::${scene.id}',
      );
      expect(annotations, hasLength(1));
      final anchor = annotations.single.anchor;
      expect(anchor.quotedText, _quote);
      expect(anchor.effectiveStart, expectedStart);
      expect(
        updatedText.substring(anchor.effectiveStart!, anchor.effectiveEnd!),
        _quote,
      );
      expect(anchor.effectiveStart, isNot(updatedText.indexOf(_quote)));
    },
  );

  test(
    'relocates a persisted annotation that was not refreshed in memory before export',
    () async {
      final exportDir = Directory.systemTemp.createTempSync(
        'n0vel_anno_persist_',
      );
      addTearDown(() => exportDir.deleteSync(recursive: true));
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '持久化批注定位');
      workspace.createScene('第一章 对白', chapterLabel: '第 1 章');
      final quickMarks = registry.resolve<QuickMarkStore>();
      await draft.updateTextAndPersist(_initialText);
      final initialStart = _initialText.lastIndexOf(_quote);
      await quickMarks.addAnnotation(
        category: QuickMarkCategory.custom,
        documentText: _initialText,
        startOffset: initialStart,
        endOffset: initialStart + _quote.length,
        note: '第二条对白',
      );
      final firstScopeId = workspace.currentSceneScopeId;

      const updatedText = '$_prependedParagraph$_initialText';
      await draft.updateTextAndPersist(updatedText);
      workspace.createScene('第二章 后续', chapterLabel: '第 2 章');
      expect(quickMarks.activeProjectId, isNot(firstScopeId));
      final persisted = quickMarks.annotationsForScene(firstScopeId).single;
      expect(persisted.anchor.matchState, AnchorMatchState.exact);

      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
        quickMarkStore: quickMarks,
      );
      final plan = await prepareExternalImportFromPaths([exported.zipPath]);
      final bundle = plan.annotationScenes.singleWhere(
        (scene) => scene.sceneTitle == '第一章 对白',
      );
      final expectedStart = updatedText.lastIndexOf(_quote);
      final record = bundle.annotations.single;
      expect(record.quotedText, _quote);
      expect(record.startOffset, expectedStart);
      expect(record.endOffset, expectedStart + _quote.length);
      expect(record.offsetReliable, isTrue);
    },
  );

  test(
    'import skips an ambiguous annotation until the author chooses a position',
    () async {
      const body = '开场白。\n甲说：“知道了。”\n\n乙说：“知道了。”\n收束。';
      final firstStart = body.indexOf(_quote);
      final secondStart = body.lastIndexOf(_quote);
      final plan = _ambiguousPlan(body, staleStart: 0);

      final prompts = findAmbiguousAnnotationPlacements(plan);
      expect(prompts, hasLength(1));
      final prompt = prompts.single;
      expect(prompt.key, importedAnnotationPlacementKey(0, 0));
      expect(prompt.sceneTitle, '第一章 对白');
      expect(prompt.chapterLabel, '第 1 章');
      expect(prompt.quotedText, _quote);
      expect(prompt.note, '第二条');
      expect(prompt.candidates.map((candidate) => candidate.startOffset), [
        firstStart,
        secondStart,
      ]);
      expect(prompt.candidates[0].snippet, contains('甲说'));
      expect(prompt.candidates[1].snippet, contains('乙说'));

      final skippedRegistry = createTestRegistry();
      addTearDown(skippedRegistry.disposeAll);
      final skippedWorkspace = skippedRegistry.resolve<AppWorkspaceStore>();
      final skippedDraft = skippedRegistry.resolve<AppDraftStore>();
      final skippedMarks = skippedRegistry.resolve<QuickMarkStore>();
      final skipped = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: skippedWorkspace,
        draftStore: skippedDraft,
        quickMarkStore: skippedMarks,
      );
      expect(skipped.annotationCount, 0);
      expect(skipped.skippedAnnotationCount, 1);
      final skippedScene = skippedWorkspace.scenes.single;
      expect(
        skippedMarks.annotationsForScene(
          '${skipped.project.id}::${skippedScene.id}',
        ),
        isEmpty,
      );

      final chosenRegistry = createTestRegistry();
      addTearDown(chosenRegistry.disposeAll);
      final chosenWorkspace = chosenRegistry.resolve<AppWorkspaceStore>();
      final chosenDraft = chosenRegistry.resolve<AppDraftStore>();
      final chosenMarks = chosenRegistry.resolve<QuickMarkStore>();
      final chosen = await applyExternalImportPlan(
        plan: plan.copyWith(
          annotationPlacementSelections: {
            importedAnnotationPlacementKey(0, 0): secondStart,
          },
        ),
        workspaceStore: chosenWorkspace,
        draftStore: chosenDraft,
        quickMarkStore: chosenMarks,
      );
      expect(chosen.annotationCount, 1);
      expect(chosen.skippedAnnotationCount, 0);
      final chosenScene = chosenWorkspace.scenes.single;
      final chosenAnnotation = chosenMarks
          .annotationsForScene('${chosen.project.id}::${chosenScene.id}')
          .single;
      expect(chosenAnnotation.anchor.effectiveStart, secondStart);
      expect(
        body.substring(
          chosenAnnotation.anchor.effectiveStart!,
          chosenAnnotation.anchor.effectiveEnd!,
        ),
        _quote,
      );

      final skipChoiceRegistry = createTestRegistry();
      addTearDown(skipChoiceRegistry.disposeAll);
      final skipChoice = await applyExternalImportPlan(
        plan: plan.copyWith(
          annotationPlacementSelections: {
            importedAnnotationPlacementKey(0, 0): null,
          },
        ),
        workspaceStore: skipChoiceRegistry.resolve<AppWorkspaceStore>(),
        draftStore: skipChoiceRegistry.resolve<AppDraftStore>(),
        quickMarkStore: skipChoiceRegistry.resolve<QuickMarkStore>(),
      );
      expect(skipChoice.annotationCount, 0);
      expect(skipChoice.skippedAnnotationCount, 1);
    },
  );

  test(
    'imports a unique annotation with unverified offsets without asking the author',
    () async {
      const body = '开场白。\n甲说：“知道了。”\n收束。';
      final start = body.indexOf(_quote);
      final plan = _ambiguousPlan(body, staleStart: 0, offsetReliable: false);
      expect(findAmbiguousAnnotationPlacements(plan), isEmpty);

      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      final quickMarks = registry.resolve<QuickMarkStore>();
      final result = await applyExternalImportPlan(
        plan: plan,
        workspaceStore: workspace,
        draftStore: draft,
        quickMarkStore: quickMarks,
      );
      expect(result.annotationCount, 1);
      expect(result.skippedAnnotationCount, 0);
      final scene = workspace.scenes.single;
      final annotation = quickMarks
          .annotationsForScene('${result.project.id}::${scene.id}')
          .single;
      expect(annotation.anchor.effectiveStart, start);
      expect(annotation.anchor.quotedText, _quote);
    },
  );

  test(
    'annotation JSON without offsetReliable is rejected as incomplete',
    () {
      expect(
        () => ImportedAnnotationRecord.fromJson({
          'category': 'custom',
          'note': '缺少信任标记',
          'status': 'open',
          'quotedText': _quote,
          'startOffset': 4,
          'endOffset': 8,
          'createdAtMs': 1,
          'updatedAtMs': 1,
        }),
        throwsA(isA<FormatException>()),
      );
      final canonical = ImportedAnnotationRecord.fromJson({
        'category': 'custom',
        'note': '当前格式批注',
        'status': 'open',
        'quotedText': _quote,
        'startOffset': 4,
        'endOffset': 8,
        'offsetReliable': false,
        'createdAtMs': 1,
        'updatedAtMs': 1,
      });
      expect(canonical.offsetReliable, isFalse);
      expect(canonical.toJson()['offsetReliable'], isFalse);
    },
  );

  testWidgets(
    'annotation placement dialog requires a choice for every ambiguous annotation',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const prompts = [
        ImportedAnnotationPlacementPrompt(
          key: '0:0',
          sceneTitle: '第一章 对白',
          chapterLabel: '第 1 章',
          volumeTitle: '第二卷 故乡',
          note: '第二条',
          quotedText: _quote,
          candidates: [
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
        ),
        ImportedAnnotationPlacementPrompt(
          key: '0:1',
          sceneTitle: '第一章 对白',
          chapterLabel: '第 1 章',
          volumeTitle: '第二卷 故乡',
          note: '不导入测试',
          quotedText: _quote,
          candidates: [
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
        ),
      ];
      Map<String, int?>? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => MaterialButton(
                onPressed: () async {
                  result = await showImportedAnnotationPlacementDialog(
                    context,
                    prompts: prompts,
                  );
                },
                child: const Text('打开确认'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开确认'));
      await tester.pumpAndSettle();
      expect(find.text('确认批注位置'), findsOneWidget);
      FilledButton confirmButton() => tester.widget<FilledButton>(
        find.byKey(
          const ValueKey<String>('annotation-placement-confirm-button'),
        ),
      );
      expect(confirmButton().onPressed, isNull);
      expect(find.text('已选择 0 / 2 条，还差 2 条'), findsOneWidget);
      expect(find.text('还有 2 条批注未选择，全部选择后才能导入。'), findsOneWidget);
      expect(find.text('未选择'), findsNWidgets(2));
      expect(find.text('取消本次导入'), findsOneWidget);
      expect(find.text('1. 第二卷 故乡 · 第一章 对白'), findsOneWidget);
      expect(find.text('备注：第二条'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('annotation-placement-0:0-30')),
      );
      await tester.pump();
      expect(confirmButton().onPressed, isNull);
      expect(find.text('已选择 1 / 2 条，还差 1 条'), findsOneWidget);
      expect(find.text('已选第 2 处'), findsOneWidget);
      expect(find.text('未选择'), findsOneWidget);

      final skipTile = find.byKey(
        const ValueKey<String>('annotation-placement-0:1-skip'),
      );
      await tester.ensureVisible(skipTile);
      await tester.pumpAndSettle();
      await tester.tap(skipTile);
      await tester.pump();
      expect(confirmButton().onPressed, isNotNull);
      expect(find.text('已全部选择'), findsOneWidget);
      expect(find.text('已选择跳过'), findsOneWidget);
      expect(find.text('还有 1 条批注未选择，全部选择后才能导入。'), findsNothing);

      await tester.tap(
        find.byKey(
          const ValueKey<String>('annotation-placement-confirm-button'),
        ),
      );
      await tester.pumpAndSettle();
      expect(result, {'0:0': 30, '0:1': null});
    },
  );
}

ExternalImportPlan _ambiguousPlan(
  String body, {
  required int staleStart,
  bool offsetReliable = true,
}) {
  return ExternalImportPlan(
    bookTitle: '歧义测试',
    items: [
      ImportedDocumentItem(
        sourceName: '第一章.md',
        content: '# 第一章 对白\n\n$body',
        role: ImportedDocumentRole.manuscript,
        exportedChapter: ParsedChapter(
          title: '第一章 对白',
          body: body,
          sourcePath: '第一章.md',
        ),
      ),
    ],
    annotationScenes: [
      ImportedSceneAnnotations(
        sceneTitle: '第一章 对白',
        chapterLabel: '第 1 章',
        manuscriptPath: '第一章.md',
        annotations: [
          ImportedAnnotationRecord(
            category: 'custom',
            note: '第二条',
            status: 'open',
            quotedText: _quote,
            startOffset: staleStart,
            endOffset: staleStart + _quote.length,
            offsetReliable: offsetReliable,
            createdAtMs: 1,
            updatedAtMs: 1,
          ),
        ],
      ),
    ],
  );
}

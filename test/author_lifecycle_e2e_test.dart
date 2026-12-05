import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/llm/app_llm_client.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/import_export/data/external_document_importer.dart';
import 'package:novel_writer/features/import_export/data/markdown_zip_exporter.dart';
import 'package:novel_writer/features/story_generation/domain/literary_quality_models.dart';
import 'package:novel_writer/features/style/data/style_calibrator.dart';
import 'package:novel_writer/features/style/presentation/reference_materials_page.dart';
import 'package:novel_writer/features/workbench/data/chapter_quality_report_store.dart';
import 'package:novel_writer/features/workbench/domain/chapter_quality_report_models.dart';
import 'package:novel_writer/features/workbench/domain/publishing_platform_rubric.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_shell_page.dart';

import 'test_support/fake_app_llm_client.dart';
import 'test_support/literary_quality_test_data.dart';
import 'test_support/test_registry.dart';

void main() {
  test(
    'multi-platform rubric scores and advice differentiate Qidian, JJWXC, Tomato, Qimao, and Literary',
    () {
      final asymmetricCraft = CraftScore(
        dimensions: const {
          'prosePrecision': 94,
          'paragraphFunction': 76,
          'scenePressure': 72,
          'characterVoice': 90,
          'informationControl': 78,
          'coherence': 86,
          'completenessAndTurn': 74,
        },
      );

      final literaryScore = PublishingPlatformTrack.literary
          .computePlatformScore(asymmetricCraft);
      final tomatoScore = PublishingPlatformTrack.tomato.computePlatformScore(
        asymmetricCraft,
      );
      final jjwxcScore = PublishingPlatformTrack.jjwxc.computePlatformScore(
        asymmetricCraft,
      );

      expect(literaryScore, greaterThan(tomatoScore));
      expect(jjwxcScore, greaterThan(tomatoScore));

      for (final track in PublishingPlatformTrack.values) {
        final tips = track.buildPlatformSuggestions(asymmetricCraft);
        expect(tips, isNotEmpty);
      }
      expect(
        PublishingPlatformTrack.tomato
            .buildPlatformSuggestions(asymmetricCraft)
            .join(),
        contains('300 字'),
      );
      expect(
        PublishingPlatformTrack.qidian
            .buildPlatformSuggestions(asymmetricCraft)
            .join(),
        contains('起点'),
      );
      expect(
        PublishingPlatformTrack.qimao
            .buildPlatformSuggestions(asymmetricCraft)
            .join(),
        contains('反转'),
      );
    },
  );

  testWidgets(
    'full author lifecycle E2E: auto status transitions -> multi-platform AI rating -> style calibration -> zip export/import',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final capturedPrompts = <String>[];
      final llm = FakeAppLlmClient(
        responder: (request) {
          capturedPrompts.add(
            request.messages.map((m) => m.content).join('\n'),
          );
          final quality = cleanLiteraryQualityModelOutput();
          return AppLlmChatResult.success(text: jsonEncode(quality));
        },
      );

      final registry = createTestRegistry(llmClient: llm);
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      final settings = registry.resolve<AppSettingsStore>();
      final reports = registry.resolve<ChapterQualityReportStore>();

      await settings.save(
        providerName: 'OpenAI',
        baseUrl: 'https://api.openai.com/v1',
        model: 'gpt-4.1-mini',
        apiKey: 'sk-test-e2e',
      );

      // Stage 1: Book creation with initial style profile & empty outline scene
      workspace.createProject(
        projectName: '潮声账本',
        genre: '悬疑推理',
        summary: '旧港失踪案与跨海账本。',
      );
      workspace.saveCustomStyleProfile(
        buildInitialStyleProfile(
          title: '潮声账本',
          genre: '悬疑推理',
          summary: '旧港失踪案与跨海账本。',
        ),
      );
      final char1 = workspace.createCharacter();
      workspace.updateCharacter(
        characterId: char1.id,
        name: '林澄',
        role: '主角',
        summary: '冷静克制的海关巡查员。',
      );
      final world1 = workspace.createWorldNode();
      workspace.updateWorldNode(
        nodeId: world1!.id,
        title: '北栈房',
        type: '设定',
        summary: '旧港区的货物中转仓库。',
      );

      // Chapter 1: Pure AI draft (should remain excluded from style calibration)
      workspace.createScene('第一章 AI初稿', chapterLabel: '第 1 章');
      final ch1 = workspace.currentScene;
      workspace.updateSceneWritingStatus(
        sceneId: ch1.id,
        status: SceneWritingStatus.aiDraft,
      );
      draft.updateText('他缓缓走过漫长的海滨长廊，心中涌起一阵难以言喻的复杂情绪，仿佛整个世界都在这一刻静止了下来。');
      await draft.flushPersistence();

      // Chapter 2: Starts empty as outline, then author writes & polishes
      workspace.createScene('第二章 暗潮', chapterLabel: '第 2 章');
      final ch2 = workspace.currentScene;
      workspace.updateSceneWritingStatus(
        sceneId: ch2.id,
        status: SceneWritingStatus.outline,
      );
      draft.updateText('');
      await draft.flushPersistence();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [serviceRegistryProvider.overrideWithValue(registry)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const WorkbenchShellPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify manual status clutter is gone from "更多" menu
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      expect(find.textContaining('状态：'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Stage 2: Author types prose -> automatic outline -> drafting transition
      const authorProse =
          '　　潮水退去之后，码头石阶发冷。我提着煤油灯走近第三根系缆桩。\n'
          '　　“你晚了二十分钟。”礁石阴影里有人开口，声音压得很低。\n'
          '　　“账本不在海关库房。”我把油纸包按在栏杆上，“我绕去北栈房核了一遍，缺了三页。”\n'
          '　　海风掠过铁皮屋顶，吹得灯焰一阵摇晃。我盯着他的袖口，那里沾着未干的红印泥。';
      await tester.enterText(
        find.byKey(WorkbenchShellPage.editorTextFieldKey),
        authorProse,
      );
      await tester.pumpAndSettle();
      expect(workspace.currentScene.writingStatus, SceneWritingStatus.drafting);

      // Save snapshot (Cmd/Ctrl+S) creates a manual snapshot WITHOUT marking
      // the scene completed or firing an unrequested AI rating.
      final modifier = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();

      expect(workspace.currentScene.writingStatus, SceneWritingStatus.drafting);
      expect(reports.latestReadyReport, isNull);

      // Stage 3: Trigger rating in "章节评分" drawer, verify scope label & track isolation
      await tester.tap(find.text('批改'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('章节评分'));
      await tester.pumpAndSettle();

      expect(find.text('评分范围：当前场景正文'), findsOneWidget);
      await tester.tap(find.text('立即评分'));
      await tester.pumpAndSettle();

      expect(reports.latestReadyReport, isNotNull);
      expect(capturedPrompts.last, contains('Qidian (起点中文网)'));
      expect(find.text('起点中文网 适配评分'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('platform-track-jjwxc')),
      );
      await tester.pumpAndSettle();
      // Jinjiang has its own isolated track slot and starts unrated.
      expect(find.text('本章尚未评分'), findsOneWidget);
      expect(find.text('起点中文网 适配评分'), findsNothing);

      await tester.tap(find.text('立即评分'));
      await tester.pumpAndSettle();
      expect(capturedPrompts.last, contains('Jinjiang (晋江文学城)'));
      expect(find.text('晋江文学城 适配评分'), findsOneWidget);
      // Cross-track history must not emit a misleading comparison delta.
      expect(reports.comparisonForTrack(PublishingPlatformTrack.jjwxc), isNull);

      // Switching back to Qidian immediately shows Qidian's own report.
      await tester.tap(
        find.byKey(const ValueKey<String>('platform-track-qidian')),
      );
      await tester.pumpAndSettle();
      expect(find.text('起点中文网 适配评分'), findsOneWidget);

      // Mark completed explicitly, then edit prose -> status reverts to revising & report stales
      workspace.updateSceneWritingStatus(
        sceneId: workspace.currentScene.id,
        status: SceneWritingStatus.completed,
      );
      await tester.pumpAndSettle();
      expect(
        workspace.currentScene.writingStatus,
        SceneWritingStatus.completed,
      );

      await tester.enterText(
        find.byKey(WorkbenchShellPage.editorTextFieldKey),
        '$authorProse\n　　远处汽笛响了一声。',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(workspace.currentScene.writingStatus, SceneWritingStatus.revising);
      expect(reports.latestReport?.status, QualityReportStatus.stale);

      // Stage 4: Style calibration excludes pure AI draft and calibrates from author prose
      await tester.pumpWidget(
        ProviderScope(
          overrides: [serviceRegistryProvider.overrideWithValue(registry)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const ReferenceMaterialsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(ReferenceMaterialsPage.calibrateButtonKey));
      await tester.pumpAndSettle();

      expect(workspace.styleFacade.selectedStyleProfile?.source, 'calibrated');
      expect(find.textContaining('视角：第一人称受限'), findsOneWidget);
      expect(find.textContaining('已自动排除 1 章纯 AI 初稿'), findsWidgets);

      // Stage 5: Export to formatted Markdown .zip and round-trip re-import
      final exportDir = Directory.systemTemp.createTempSync('n0vel_e2e_zip_');
      addTearDown(() => exportDir.deleteSync(recursive: true));

      final exported = await exportProjectAsMarkdownZip(
        workspaceStore: workspace,
        draftStore: draft,
        outputDirectory: exportDir,
      );
      expect(File(exported.zipPath).existsSync(), isTrue);
      expect(exported.chapterCount, 2);

      final reimportPlan = await prepareExternalImportFromPaths([
        exported.zipPath,
      ]);
      expect(reimportPlan.bookTitle, '潮声账本');
      expect(reimportPlan.chapterCount, 2);
      expect(reimportPlan.characterCount, 1);
      expect(reimportPlan.worldSettingCount, 1);

      final freshRegistry = createTestRegistry();
      addTearDown(freshRegistry.disposeAll);
      final freshWorkspace = freshRegistry.resolve<AppWorkspaceStore>();
      final freshDraft = freshRegistry.resolve<AppDraftStore>();
      final imported = await applyExternalImportPlan(
        plan: reimportPlan,
        workspaceStore: freshWorkspace,
        draftStore: freshDraft,
      );
      expect(imported.project.title, '潮声账本');
      expect(imported.chapterCount, 2);
      final restoredCh2 = await freshDraft.readTextForScope(
        '${imported.project.id}::${freshWorkspace.scenes[1].id}',
      );
      expect(restoredCh2, contains('码头石阶发冷'));
      expect(restoredCh2, contains('远处汽笛响了一声'));
    },
  );
}

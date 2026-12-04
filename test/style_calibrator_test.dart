import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/style/data/style_calibrator.dart';
import 'package:novel_writer/features/style/presentation/reference_materials_page.dart';

import 'test_support/test_registry.dart';

void main() {
  test('analyzes prose style dimensions from edited Chinese manuscript', () {
    const sample = '''
　　潮水退去之后，码头石阶发冷。我提着灯走近第三根系缆桩。
　　“你晚了二十分钟。”阴影里有人开口。
　　“账本不在海关库房。”我把油纸包按在栏杆上，“我绕去北栈房核了一遍。”
　　风声掠过铁皮屋顶。我盯着他的袖口，那里沾着没擦干净的红印泥。
''';
    final metrics = analyzeProseStyle(sample);
    expect(metrics.charCount, greaterThan(80));
    expect(metrics.pov, '第一人称受限');
    expect(metrics.sentenceLengthLabel, anyOf('短句', '短中句'));
    expect(metrics.dialogueRatioLabel, anyOf('中', '高'));
    expect(metrics.pacingLabel, '紧凑');
  });

  test('builds initial style profile tailored to genre on book creation', () {
    final profile = buildInitialStyleProfile(
      title: '暗港账本',
      genre: '悬疑推理',
      summary: '跨海追查旧港账本。',
    );
    expect(profile.source, 'book_creation');
    expect(profile.jsonData['pacing'], '紧凑');
    expect(profile.jsonData['sentence_length'], '短中句');
  });

  testWidgets(
    'ReferenceMaterialsPage calibrates style from prose and creates manual profile',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '暗港账本', genre: '悬疑');
      workspace.createScene('第一章 AI初稿', chapterLabel: '第 1 章');
      final aiScene = workspace.currentScene;
      workspace.updateSceneWritingStatus(
        sceneId: aiScene.id,
        status: SceneWritingStatus.aiDraft,
      );
      draft.updateText(
        '他缓缓走过漫长而辉煌的廊桥，心中涌起一阵难以言喻的复杂情绪，仿佛整个世界都在这一刻静止了下来，令人感慨万千，久久不能平静。他再次停下脚步，望着远方微微泛白的晨雾。',
      );
      await draft.flushPersistence();

      workspace.createScene('第二章 作者精校', chapterLabel: '第 2 章');
      final polishedScene = workspace.currentScene;
      workspace.updateSceneWritingStatus(
        sceneId: polishedScene.id,
        status: SceneWritingStatus.completed,
      );
      draft.updateText('''
　　潮水退去之后，码头石阶发冷。我提着灯走近第三根系缆桩，鞋底踩在湿滑的青苔上发出轻响。
　　“你晚了二十分钟。”阴影里有人开口，声音压得很低。
　　“账本不在海关库房。”我把油纸包按在栏杆上，“我绕去北栈房核了一遍，缺了三页。”
　　海风掠过铁皮屋顶，吹得灯焰一阵摇晃。我盯着他的袖口，那里还沾着一点没擦干净的红印泥。
''');
      await draft.flushPersistence();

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

      final initialCount = workspace.styleFacade.styleProfiles.length;

      await tester.tap(find.byKey(ReferenceMaterialsPage.calibrateButtonKey));
      await tester.pumpAndSettle();

      expect(workspace.styleFacade.styleProfiles, hasLength(initialCount + 1));
      expect(workspace.styleFacade.selectedStyleProfile?.source, 'calibrated');
      expect(find.textContaining('视角：第一人称受限'), findsOneWidget);
      expect(find.textContaining('已自动排除 1 章 AI 初稿'), findsWidgets);

      await tester.tap(
        find.byKey(ReferenceMaterialsPage.createManualButtonKey),
      );
      await tester.pumpAndSettle();
      expect(find.text('创建文风档案'), findsOneWidget);
      await tester.tap(find.text('保存并启用'));
      await tester.pumpAndSettle();

      expect(workspace.styleFacade.styleProfiles, hasLength(initialCount + 2));
      expect(workspace.styleFacade.selectedStyleProfile?.source, 'manual');
    },
  );
}

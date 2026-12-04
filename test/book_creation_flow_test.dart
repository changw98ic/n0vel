import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;
import 'package:novel_writer/app/state/app_authoring_storage_io_support.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/llm/app_llm_client.dart';
import 'package:novel_writer/app/navigation/route_registration.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_workspace_storage.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/projects/presentation/project_list_page.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_shell_page.dart';

import 'test_support/fake_app_llm_client.dart';
import 'test_support/test_registry.dart';

void main() {
  final newWork = find.byKey(ProjectListPage.newProjectButtonKey);
  final draft = find.text('写草稿');
  final fullBook = find.text('完整开书');
  final input = find.byKey(const ValueKey('book-chat-input'));

  Future<AppWorkspaceStore> openShelf(
    WidgetTester tester,
    FakeAppLlmClient ai, {
    bool configured = false,
    InMemoryAppWorkspaceStorage? storage,
    String? discussionsDbPath,
    bool existingBook = false,
  }) async {
    registerAppRoutes();
    await tester.binding.setSurfaceSize(const Size(1040, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final registry = createTestRegistry(llmClient: ai);
    addTearDown(registry.disposeAll);
    if (discussionsDbPath != null) {
      registry.registerFactory<sqlite3.Database>(
        (_) => openAuthoringDatabase(discussionsDbPath),
      );
    }
    if (storage != null) {
      registry.registerFactory<AppWorkspaceStore>(
        (_) => AppWorkspaceStore(storage: storage),
      );
    }
    final workspace = registry.resolve<AppWorkspaceStore>();
    if (existingBook) workspace.createProject(projectName: '另一本书');
    await registry.resolve<AppSettingsStore>().setOnboardingCompleted(true);
    if (configured) {
      await registry.resolve<AppSettingsStore>().save(
        providerName: '测试模型',
        baseUrl: 'https://example.test/v1',
        model: 'gpt-4.1-mini',
        apiKey: 'test-key',
      );
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [serviceRegistryProvider.overrideWithValue(registry)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const ProjectListPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return workspace;
  }

  Future<void> openChoices(WidgetTester tester) async {
    if (find.text('新建作品').evaluate().isNotEmpty) {
      expect(draft, findsNothing);
      expect(fullBook, findsNothing);
      await tester.tap(newWork);
      await tester.pumpAndSettle();
    }
    expect(draft, findsOneWidget);
    expect(fullBook, findsOneWidget);
    expect(input, findsNothing);
  }

  testWidgets('dismissing the creation choices leaves the shelf unchanged', (
    tester,
  ) async {
    final ai = FakeAppLlmClient();
    final workspace = await openShelf(tester, ai, existingBook: true);
    final originalProject = workspace.currentProjectId;
    await openChoices(tester);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(workspace.projects, hasLength(1));
    expect(workspace.currentProjectId, originalProject);
    expect(newWork, findsOneWidget);
    expect(draft, findsNothing);
    expect(fullBook, findsNothing);
    expect(ai.requests, isEmpty);
  });

  for (final existingBook in [false, true]) {
    testWidgets(
      'selecting draft opens the editor, existing book=$existingBook',
      (tester) async {
        final ai = FakeAppLlmClient();
        final workspace = await openShelf(
          tester,
          ai,
          existingBook: existingBook,
        );
        await openChoices(tester);
        await tester.tap(draft);
        await tester.pumpAndSettle();
        expect(
          find.byKey(WorkbenchShellPage.editorTextFieldKey),
          findsOneWidget,
        );
        expect(workspace.projects, hasLength(existingBook ? 2 : 1));
        expect(workspace.currentProjectOrNull!.genre, '草稿');
        expect(workspace.scenes, hasLength(1));
        expect(ai.requests, isEmpty);
        expect(ai.streamRequests, isEmpty);
      },
    );
  }

  testWidgets('an unconfigured chat keeps the idea without creating a book', (
    tester,
  ) async {
    final ai = FakeAppLlmClient();
    final workspace = await openShelf(tester, ai);
    await openChoices(tester);
    await tester.tap(fullBook);
    await tester.pumpAndSettle();
    expect(input, findsOneWidget);
    expect(find.text('作品名称'), findsNothing);
    await tester.enterText(input, '灯塔里住着一位老人。');
    await tester.tap(find.text('发送'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, '灯塔里住着一位老人。');
    expect(find.text('AI 设置'), findsOneWidget);
    expect(workspace.projects, isEmpty);
    expect(ai.requests, isEmpty);
    expect(ai.streamRequests, isEmpty);
  });

  testWidgets(
    'reopens either unfinished discussion and completes only the selected book',
    (tester) async {
      const firstIdea = '长夜里的渡船。';
      const nextIdea = '再加入一位故人。';
      const secondIdea = '无人的钟楼。';
      const reply = '渡船会停靠哪座岛？';
      const proposal =
          '{"title":"钟楼","genre":"悬疑","summary":"守钟人寻找失去的钟声。",'
          '"scenes":[],"characters":[],"worldNodes":[]}';
      final replies = [reply, '谁听到了钟声？', proposal].iterator;
      final ai = FakeAppLlmClient(
        responder: (_) {
          expect(replies.moveNext(), isTrue);
          return AppLlmChatResult.success(text: replies.current);
        },
      );
      final temp = Directory.systemTemp.createTempSync(
        'novel-discussion-resume-',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      final path = '${temp.path}/authoring.db';
      await openShelf(tester, ai, configured: true, discussionsDbPath: path);

      Future<void> tap(Finder button) async {
        await tester.pump();
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      Future<void> openBook() async {
        await openChoices(tester);
        await tap(fullBook);
      }

      await openBook();
      await tester.enterText(input, firstIdea);
      await tap(find.text('发送'));
      await tester.enterText(input, nextIdea);
      await tap(find.byTooltip('关闭'));
      await openBook();
      await tap(find.text('新建讨论'));
      await tester.enterText(input, secondIdea);
      await tap(find.text('发送'));
      await tap(find.text('整理开书方案'));
      await tap(find.byTooltip('关闭'));

      await tester.pumpWidget(const SizedBox.shrink());
      final workspace = await openShelf(
        tester,
        ai,
        configured: true,
        discussionsDbPath: path,
      );

      await openBook();
      expect(find.text('钟楼'), findsOneWidget);
      await tap(find.text(firstIdea));
      expect(tester.widget<TextField>(input).controller!.text, nextIdea);
      expect(find.text(reply), findsOneWidget);
      expect(find.text(secondIdea), findsNothing);
      await tap(find.byTooltip('关闭'));
      await openBook();
      await tap(find.text('钟楼'));
      expect(find.text('创建作品'), findsOneWidget);
      expect(find.text(secondIdea), findsOneWidget);
      expect(find.text(firstIdea), findsNothing);
      expect(workspace.projects, isEmpty);
      await tap(find.text('创建作品'));
      expect(workspace.projects.single.title, '钟楼');
      expect(ai.requests, hasLength(3));
      await tester.pumpWidget(const SizedBox.shrink());
      await openShelf(tester, ai, configured: true, discussionsDbPath: path);
      await openBook();
      expect(find.text(firstIdea), findsOneWidget);
      expect(find.text('钟楼'), findsNothing);
      expect(ai.requests, hasLength(3));
    },
  );

  testWidgets(
    'reopening after a failed cleanup retires the created book and keeps unfinished ideas',
    (tester) async {
      const plan =
          '{"title":"远山","genre":"奇幻","summary":"旅人寻找回家的路。",'
          '"scenes":[{"chapterLabel":"第一章","title":"山门","summary":"抵达山门。"}],'
          '"characters":[],"worldNodes":[]}';
      final replies = ['打算从哪里动身？', plan].iterator;
      final ai = FakeAppLlmClient(
        responder: (_) {
          expect(replies.moveNext(), isTrue);
          return AppLlmChatResult.success(text: replies.current);
        },
      );
      final workspace = await openShelf(tester, ai, configured: true);
      final registry = ProviderScope.containerOf(
        tester.element(find.byType(ProjectListPage)),
        listen: false,
      ).read(serviceRegistryProvider);
      final db = registry.resolve<sqlite3.Database>();
      db.execute("""
      CREATE TRIGGER fail_discussion_cleanup BEFORE DELETE ON book_discussions
      BEGIN SELECT RAISE(ABORT, 'test cleanup failure'); END;
    """);

      await openChoices(tester);
      await tester.tap(fullBook);
      await tester.pumpAndSettle();
      const unfinished = '下一本想写造桥的人。';
      await tester.enterText(input, unfinished);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      await openChoices(tester);
      await tester.tap(fullBook);
      await tester.pumpAndSettle();
      await tester.tap(find.text('新建讨论'));
      await tester.pumpAndSettle();
      await tester.enterText(input, '写一本寻路的书。');
      await tester.pump();
      await tester.tap(find.text('发送'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('整理开书方案'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('创建作品'));
      await tester.pumpAndSettle();
      final firstId = workspace.projects.single.id;
      expect(workspace.scenes.single.title, '山门');
      expect(find.textContaining('test cleanup failure'), findsOneWidget);
      expect(db.select('SELECT id FROM book_discussions'), hasLength(2));

      db.execute('DROP TRIGGER fail_discussion_cleanup');
      await openChoices(tester);
      await tester.tap(fullBook);
      await tester.pumpAndSettle();
      expect(find.text('未完成的开书讨论'), findsOneWidget);
      expect(find.text('远山').hitTestable(), findsNothing);
      expect(db.select('SELECT id FROM book_discussions'), hasLength(1));
      await tester.tap(find.text(unfinished));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, unfinished);
      expect(workspace.projects.single.id, firstId);
      expect(workspace.scenes.single.title, '山门');
      expect(ai.requests, hasLength(2));
    },
  );

  testWidgets('resuming an interrupted request waits for a manual retry', (
    tester,
  ) async {
    const idea = '城门上的钟停了。';
    final pending = Completer<AppLlmChatResult>();
    final ai = FakeAppLlmClient(
      responder: (_) => pending.isCompleted
          ? const AppLlmChatResult.success(text: '谁发现了停摆？')
          : pending.future,
    );
    await openShelf(tester, ai, configured: true);
    await openChoices(tester);
    await tester.tap(fullBook);
    await tester.pumpAndSettle();
    await tester.enterText(input, idea);
    await tester.pump();
    await tester.tap(find.text('发送'));
    await tester.pump();
    expect(ai.requests, hasLength(1));
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    pending.complete(const AppLlmChatResult.success(text: '这条迟到的回复应被忽略。'));
    await tester.pump();
    await openChoices(tester);
    await tester.tap(fullBook);
    await tester.pumpAndSettle();
    await tester.tap(find.text(idea));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, idea);
    expect(find.text('这条迟到的回复应被忽略。'), findsNothing);
    expect(ai.requests, hasLength(1));
    await tester.tap(find.text('发送'));
    await tester.pumpAndSettle();
    expect(ai.requests, hasLength(2));
    expect(find.text('谁发现了停摆？'), findsOneWidget);
    final transcript = ai.requests.last.messages
        .map((m) => m.content)
        .join('\n');
    expect(idea.allMatches(transcript), hasLength(1));
  });

  testWidgets('a failed send restores the message for retry', (tester) async {
    var available = false;
    final ai = FakeAppLlmClient(
      responder: (_) => available
          ? const AppLlmChatResult.success(text: '这艘船来自哪里？')
          : const AppLlmChatResult.failure(
              failureKind: AppLlmFailureKind.unauthorized,
              detail: '测试账号需要重新登录',
            ),
    );
    final workspace = await openShelf(tester, ai, configured: true);
    await openChoices(tester);
    await tester.tap(fullBook);
    await tester.pumpAndSettle();
    const idea = '船今晚进港。';
    await tester.enterText(input, idea);
    await tester.pump();
    await tester.tap(find.text('发送'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, idea);
    expect(workspace.projects, isEmpty);
    available = true;
    await tester.tap(find.text('发送'));
    await tester.pumpAndSettle();
    expect(ai.requests, hasLength(2));
    expect(find.text('这艘船来自哪里？'), findsOneWidget);
    final transcript = ai.requests.last.messages
        .map((m) => m.content)
        .join('\n');
    expect(idea.allMatches(transcript), hasLength(1));
    expect(workspace.projects, isEmpty);
  });

  testWidgets('chat keeps multiple turns and creates only the confirmed plan', (
    tester,
  ) async {
    const idea = '主人公是一名修灯人。';
    const question = '她最担心哪一盏灯熄灭？';
    const answer = '她害怕港口灯塔熄灭。';
    const followup = '那么就从一个大雾的清晨写起。';
    const plan = '''
{"title":"雾灯","genre":"悬疑","summary":"修灯人寻找失踪的船。",
 "scenes":[{"chapterLabel":"第一章","title":"晨雾","summary":"灯塔熄灭。"}],
 "characters":[{"name":"小灯","role":"主角","summary":"修灯人。"}],
 "worldNodes":[{"title":"港口","type":"地点","summary":"常年起雾。"}]}''';
    final replies = [question, followup, plan].iterator;
    final ai = FakeAppLlmClient(
      responder: (_) {
        expect(replies.moveNext(), isTrue);
        return AppLlmChatResult.success(text: replies.current);
      },
    );
    final storage = InMemoryAppWorkspaceStorage();
    final workspace = await openShelf(
      tester,
      ai,
      configured: true,
      storage: storage,
    );
    await openChoices(tester);
    await tester.tap(fullBook);
    await tester.pumpAndSettle();
    expect(input, findsOneWidget);
    expect(find.text('作品名称'), findsNothing);
    expect(ai.requests, isEmpty);
    for (final message in [idea, answer]) {
      await tester.enterText(input, message);
      await tester.pump();
      await tester.tap(find.text('发送'));
      await tester.pumpAndSettle();
    }
    expect(ai.requests, hasLength(2));
    String transcript(AppLlmChatRequest request) =>
        request.messages.map((message) => message.content).join('\n');
    for (final message in [idea, question, answer]) {
      expect(transcript(ai.requests.last), contains(message));
    }
    expect(find.text(followup), findsOneWidget);
    await tester.tap(find.text('整理开书方案'));
    await tester.pumpAndSettle();
    expect(ai.requests, hasLength(3));
    for (final message in [idea, question, answer, followup]) {
      expect(transcript(ai.requests.last), contains(message));
    }
    expect(workspace.projects, isEmpty);
    await tester.ensureVisible(find.text('创建作品'));
    await tester.tap(find.text('创建作品'));
    await tester.pumpAndSettle();
    expect(find.byKey(WorkbenchShellPage.editorTextFieldKey), findsOneWidget);
    await workspace.flushPersistence();
    final restored = AppWorkspaceStore(storage: storage);
    addTearDown(restored.dispose);
    await tester.pump();
    expect(restored.projects.single.title, '雾灯');
    expect(restored.currentProjectOrNull!.summary, '修灯人寻找失踪的船。');
    expect(restored.scenes.single.title, '晨雾');
    expect(restored.currentSceneOrNull!.title, '晨雾');
    expect(restored.characters.single.name, '小灯');
    expect(restored.worldNodes.single.title, '港口');
  });
}

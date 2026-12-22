import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/desktop_status_modal.dart';
import 'package:novel_writer/domain/chapter_outline_matcher.dart';
import 'package:novel_writer/features/scenes/presentation/scene_management_page.dart';

import 'test_support/test_registry.dart';

void main() {
  testWidgets(
    'SceneVolumePicker handles a real volume named like custom sentinel without crashing',
    (tester) async {
      await _setSurface(tester, const Size(1400, 1000));
      const sentinel = '__scene_custom_volume__';
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SceneVolumePicker(
              value: sentinel,
              options: const [sentinel, '第一卷 海港'],
              customMode: false,
              customController: controller,
              onChanged: (_) {},
              onCustomModeChanged: (_) {},
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final dropdown = tester.widget<DropdownButton<String>>(
        find.byType(DropdownButton<String>),
      );
      expect(dropdown.value, sentinel);
      final values = dropdown.items!.map((item) => item.value).toList();
      expect(values, hasLength(values.toSet().length));
      expect(values, contains(sentinel));
      expect(values, contains('${sentinel}_'));
    },
  );

  testWidgets(
    'chapter dialog _save uses stripped volume even without onChanged',
    (tester) async {
      await _setSurface(tester, const Size(1400, 1000));
      const openKey = ValueKey<String>('open-chapter-dialog');
      const labelKey = ValueKey<String>('chapter-label-field');
      final confirmed = <SceneLocationDialogResult>[];
      await _pumpDialogHost(
        tester,
        openButtonKey: openKey,
        onOpen: (context) async {
          await showChapterDialog(
            context,
            initialValue: '第 1 章 / 场景 02',
            initialVolume: '第一卷 海港',
            volumeOptions: const ['第一卷 海港'],
            fieldKey: labelKey,
            onConfirm: confirmed.add,
          );
        },
      );
      await _openDialog(tester, openKey);
      tester.widget<TextField>(find.byKey(labelKey)).controller!.text =
          '第二卷 故乡 · 第5章 / 场景 02';
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(confirmed, hasLength(1));
      expect(confirmed.single.chapterLabel, '第5章 / 场景 02');
      expect(confirmed.single.volumeTitle, '第二卷 故乡');
    },
  );

  testWidgets(
    'new scene dialog fits 900x560 at 1.3 text scale and scrolls to bottom controls',
    (tester) async {
      await _setSurface(tester, const Size(900, 560));
      NewSceneDialogResult? result;
      const openKey = ValueKey<String>('open-new-scene');
      const titleKey = ValueKey<String>('new-scene-title-field');
      await _pumpDialogHost(
        tester,
        openButtonKey: openKey,
        textScale: 1.3,
        onOpen: (context) async {
          result = await showNewSceneDialog(
            context,
            volumeOptions: const ['第一卷 海港', '第二卷 故乡', '第三卷 远行'],
            initialVolume: '第一卷 海港',
            matchOutlineCandidates: (_) => const [
              ChapterOutlineMatch(
                title: '第3章 家书',
                body: '上篇线索一。上篇线索二。上篇线索三。',
                nodeId: 'outline-0',
                groupPath: '第二卷 故乡 / 上篇',
                volumeTitle: '第二卷 故乡',
              ),
              ChapterOutlineMatch(
                title: '第3章 家书',
                body: '中篇线索一。中篇线索二。中篇线索三。',
                nodeId: 'outline-1',
                groupPath: '第二卷 故乡 / 中篇',
                volumeTitle: '第二卷 故乡',
              ),
              ChapterOutlineMatch(
                title: '第3章 家书',
                body: '下篇线索一。下篇线索二。下篇线索三。',
                nodeId: 'outline-2',
                groupPath: '第三卷 远行 / 下篇',
                volumeTitle: '第三卷 远行',
              ),
            ],
            autofocus: true,
            fieldKey: titleKey,
          );
        },
      );
      await _openDialog(tester, openKey);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byKey(titleKey), '第3章 家书');
      await tester.pump();
      expect(tester.takeException(), isNull);
      final scrollbar = tester.widget<Scrollbar>(
        find.descendant(
          of: find.byType(DesktopModalDialog),
          matching: find.byType(Scrollbar),
        ),
      );
      expect(scrollbar.thumbVisibility, isTrue);
      expect(scrollbar.controller, isNotNull);
      final bodyScrollView = tester.widget<SingleChildScrollView>(
        find.descendant(
          of: find.byType(DesktopModalDialog),
          matching: find.byType(SingleChildScrollView),
        ),
      );
      expect(
        bodyScrollView.controller!.position.maxScrollExtent,
        greaterThan(0),
      );
      final bodyScrollable = find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          )
          .first;
      final thirdCandidate = find.byKey(
        const ValueKey<String>('new-scene-outline-candidate-2'),
      );
      await tester.scrollUntilVisible(
        thirdCandidate,
        120,
        scrollable: bodyScrollable,
      );
      await tester.tap(thirdCandidate);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('已选择「第3章 家书」'), findsOneWidget);
      final pinFinder = find.byKey(NewSceneDialogKeys.pinOutline);
      await tester.scrollUntilVisible(
        pinFinder,
        120,
        scrollable: bodyScrollable,
      );
      await tester.tap(pinFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(pinFinder).value, isFalse);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(NewSceneDialogKeys.confirmButton));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.title, '第3章 家书');
      expect(result!.volumeTitle, '第三卷 远行');
      expect(result!.associateOutline, isTrue);
      expect(result!.pinOutline, isFalse);
      expect(result!.outlineNodeId, 'outline-2');
    },
  );

  testWidgets(
    'desktop modal dialog keeps opaque panel, secondary description and wrapping actions',
    (tester) async {
      await _setSurface(tester, const Size(360, 640));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child ?? const SizedBox.shrink(),
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: MaterialButton(
                key: const ValueKey<String>('open-modal'),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (dialogContext) => DesktopModalDialog(
                    title: '窄窗口弹窗',
                    description: '说明文字',
                    width: 580,
                    body: const Text('正文'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        child: const Text('取消'),
                      ),
                      OutlinedButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        child: const Text('稍后处理'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        child: const Text('创建并立即进入工作台写作'),
                      ),
                    ],
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      await _openDialog(tester, const ValueKey<String>('open-modal'));
      expect(tester.takeException(), isNull);
      final dialogContext = tester.element(find.byType(DesktopModalDialog));
      final description = tester.widget<Text>(find.text('说明文字'));
      expect(
        description.style?.color,
        Theme.of(dialogContext).colorScheme.onSurfaceVariant,
      );
      final containers = tester.widgetList<Container>(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(Container),
        ),
      );
      expect(
        containers.any((container) {
          final decoration = container.decoration;
          return decoration is BoxDecoration &&
              decoration.color != null &&
              decoration.color!.a == 1.0;
        }),
        isTrue,
      );
      final cancelRect = tester.getRect(find.widgetWithText(TextButton, '取消'));
      final outlinedRect = tester.getRect(
        find.widgetWithText(OutlinedButton, '稍后处理'),
      );
      final filledRect = tester.getRect(
        find.widgetWithText(FilledButton, '创建并立即进入工作台写作'),
      );
      expect(filledRect.top, greaterThan(cancelRect.top));
      expect(outlinedRect.right, closeTo(filledRect.right, 1.0));
      expect(cancelRect.top, closeTo(outlinedRect.top, 1.0));
      expect(cancelRect.right, lessThan(outlinedRect.right));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'new scene dialog focuses title, inherits volume, submits with Enter and validates custom volume',
    (tester) async {
      await _setSurface(tester, const Size(1400, 1000));
      const openKey = ValueKey<String>('open-new-scene');
      const titleKey = ValueKey<String>('new-scene-title-field');
      final results = <NewSceneDialogResult?>[];
      await _pumpDialogHost(
        tester,
        openButtonKey: openKey,
        onOpen: (context) async {
          results.add(
            await showNewSceneDialog(
              context,
              volumeOptions: const ['第一卷 海港'],
              initialVolume: '第一卷 海港',
              matchOutlineCandidates: (_) => const [],
              autofocus: true,
              fieldKey: titleKey,
            ),
          );
        },
      );
      await _openDialog(tester, openKey);
      expect(find.textContaining('未匹配到细纲'), findsOneWidget);
      expect(_fieldHasFocus(tester, find.byKey(titleKey)), isTrue);
      expect(
        tester
            .widget<DropdownButton<String>>(
              find.byKey(NewSceneDialogKeys.volumeField),
            )
            .value,
        '第一卷 海港',
      );
      await tester.enterText(find.byKey(titleKey), '第5章 未规划');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(results, hasLength(1));
      expect(results.single?.title, '第5章 未规划');
      expect(results.single?.volumeTitle, '第一卷 海港');
      expect(results.single?.associateOutline, isFalse);
      expect(results.single?.pinOutline, isFalse);

      await _openDialog(tester, openKey);
      await tester.enterText(find.byKey(titleKey), '第6章 新卷');
      await tester.pump();
      await tester.tap(find.byKey(NewSceneDialogKeys.volumeField));
      await tester.pumpAndSettle();
      await tester.tap(find.text('新建分卷…').last);
      await tester.pumpAndSettle();
      final customField = find.byKey(NewSceneDialogKeys.customVolumeField);
      expect(customField, findsOneWidget);
      expect(_fieldHasFocus(tester, customField), isTrue);
      expect(find.text('请输入分卷名称，或选择“未分卷”。'), findsOneWidget);
      final confirm = find.byKey(NewSceneDialogKeys.confirmButton);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byKey(NewSceneDialogKeys.confirmButton), findsOneWidget);
      expect(results, hasLength(1));
      await tester.enterText(customField, '第三卷 远行');
      await tester.pump();
      expect(find.text('请输入分卷名称，或选择“未分卷”。'), findsNothing);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(results, hasLength(2));
      expect(results.last?.title, '第6章 新卷');
      expect(results.last?.volumeTitle, '第三卷 远行');
      expect(results.last?.associateOutline, isFalse);
      expect(results.last?.pinOutline, isFalse);
    },
  );

  testWidgets(
    'new scene dialog requires choosing among tied outline candidates',
    (tester) async {
      await _setSurface(tester, const Size(1400, 1000));
      const openKey = ValueKey<String>('open-new-scene');
      const titleKey = ValueKey<String>('new-scene-title-field');
      NewSceneDialogResult? result;
      await _pumpDialogHost(
        tester,
        openButtonKey: openKey,
        onOpen: (context) async {
          result = await showNewSceneDialog(
            context,
            volumeOptions: const ['第一卷 海港', '第二卷 故乡', '第三卷 远行'],
            initialVolume: '第一卷 海港',
            matchOutlineCandidates: (_) => const [
              ChapterOutlineMatch(
                title: '第3章 家书',
                body: '上篇线索。',
                nodeId: 'outline-0',
                groupPath: '第二卷 故乡 / 上篇',
                volumeTitle: '第二卷 故乡',
              ),
              ChapterOutlineMatch(
                title: '第3章 家书',
                body: '下篇线索。',
                nodeId: 'outline-1',
                groupPath: '第三卷 远行 / 下篇',
                volumeTitle: '第三卷 远行',
              ),
            ],
            fieldKey: titleKey,
          );
        },
      );
      await _openDialog(tester, openKey);
      await tester.enterText(find.byKey(titleKey), '第3章 家书');
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('new-scene-outline-candidate-0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('new-scene-outline-candidate-1')),
        findsOneWidget,
      );
      expect(find.byKey(NewSceneDialogKeys.associateOutline), findsNothing);
      expect(find.text('上篇线索。'), findsOneWidget);
      expect(find.text('下篇线索。'), findsOneWidget);
      expect(find.text('第二卷 故乡'), findsOneWidget);
      expect(find.text('第三卷 远行'), findsOneWidget);
      expect(
        tester
            .widget<DropdownButton<String>>(
              find.byKey(NewSceneDialogKeys.volumeField),
            )
            .value,
        '第一卷 海港',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('new-scene-outline-candidate-1')),
      );
      await tester.pump();
      expect(
        tester
            .widget<DropdownButton<String>>(
              find.byKey(NewSceneDialogKeys.volumeField),
            )
            .value,
        '第三卷 远行',
      );
      expect(find.byKey(NewSceneDialogKeys.associateOutline), findsOneWidget);
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(NewSceneDialogKeys.associateOutline),
            )
            .value,
        isTrue,
      );
      expect(find.text('已选择「第3章 家书」'), findsOneWidget);
      await tester.tap(find.byKey(NewSceneDialogKeys.confirmButton));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.volumeTitle, '第三卷 远行');
      expect(result!.associateOutline, isTrue);
      expect(result!.pinOutline, isTrue);
      expect(result!.outlineNodeId, 'outline-1');
    },
  );

  testWidgets('new scene dialog auto-selects a single outline candidate', (
    tester,
  ) async {
    await _setSurface(tester, const Size(1400, 1000));
    const openKey = ValueKey<String>('open-new-scene');
    const titleKey = ValueKey<String>('new-scene-title-field');
    NewSceneDialogResult? result;
    await _pumpDialogHost(
      tester,
      openButtonKey: openKey,
      onOpen: (context) async {
        result = await showNewSceneDialog(
          context,
          volumeOptions: const ['第二卷 故乡'],
          matchOutlineCandidates: (_) => const [
            ChapterOutlineMatch(
              title: '第3章 家书',
              body: '信到了。',
              nodeId: 'outline-new',
              groupPath: '第二卷 故乡 / 上篇',
              volumeTitle: '第二卷 故乡',
            ),
          ],
          fieldKey: titleKey,
        );
      },
    );
    await _openDialog(tester, openKey);
    await tester.enterText(find.byKey(titleKey), '第3章 家书');
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('new-scene-outline-candidate-0')),
      findsNothing,
    );
    expect(
      tester
          .widget<DropdownButton<String>>(
            find.byKey(NewSceneDialogKeys.volumeField),
          )
          .value,
      '第二卷 故乡',
    );
    expect(find.text('已找到「第3章 家书」'), findsOneWidget);
    expect(find.text('信到了。'), findsOneWidget);
    await tester.tap(find.byKey(NewSceneDialogKeys.confirmButton));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.volumeTitle, '第二卷 故乡');
    expect(result!.associateOutline, isTrue);
    expect(result!.pinOutline, isTrue);
    expect(result!.outlineNodeId, 'outline-new');
  });

  testWidgets(
    'new scene dialog returns null outlineNodeId when no candidate is chosen',
    (tester) async {
      await _setSurface(tester, const Size(1400, 1000));
      const openKey = ValueKey<String>('open-new-scene');
      const titleKey = ValueKey<String>('new-scene-title-field');
      NewSceneDialogResult? result;
      await _pumpDialogHost(
        tester,
        openButtonKey: openKey,
        onOpen: (context) async {
          result = await showNewSceneDialog(
            context,
            volumeOptions: const ['第一卷 海港', '第二卷 故乡'],
            initialVolume: '第一卷 海港',
            matchOutlineCandidates: (_) => const [
              ChapterOutlineMatch(
                title: '第3章 家书',
                body: '上篇线索。',
                nodeId: 'outline-0',
                groupPath: '第二卷 故乡 / 上篇',
                volumeTitle: '第二卷 故乡',
              ),
              ChapterOutlineMatch(
                title: '第3章 家书',
                body: '下篇线索。',
                nodeId: 'outline-1',
                groupPath: '第二卷 故乡 / 下篇',
                volumeTitle: '第二卷 故乡',
              ),
            ],
            fieldKey: titleKey,
          );
        },
      );
      await _openDialog(tester, openKey);
      await tester.enterText(find.byKey(titleKey), '第3章 家书');
      await tester.pump();
      await tester.tap(find.byKey(NewSceneDialogKeys.confirmButton));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.volumeTitle, '第一卷 海港');
      expect(result!.associateOutline, isFalse);
      expect(result!.pinOutline, isFalse);
      expect(result!.outlineNodeId, isNull);
    },
  );

  testWidgets(
    'unchecking outline association restores initial or manual volume and disables pin',
    (tester) async {
      await _setSurface(tester, const Size(1400, 1000));
      const openKey = ValueKey<String>('open-new-scene');
      const titleKey = ValueKey<String>('new-scene-title-field');
      NewSceneDialogResult? result;
      await _pumpDialogHost(
        tester,
        openButtonKey: openKey,
        onOpen: (context) async {
          result = await showNewSceneDialog(
            context,
            volumeOptions: const ['第一卷 海港', '第二卷 故乡', '第三卷 远行'],
            initialVolume: '第一卷 海港',
            matchOutlineCandidates: (_) => const [
              ChapterOutlineMatch(
                title: '第3章 家书',
                body: '信到了。',
                nodeId: 'outline-home-letter',
                groupPath: '第二卷 故乡 / 上篇',
                volumeTitle: '第二卷 故乡',
              ),
            ],
            fieldKey: titleKey,
          );
        },
      );
      await _openDialog(tester, openKey);
      await tester.enterText(find.byKey(titleKey), '第3章 家书');
      await tester.pump();
      expect(
        tester
            .widget<DropdownButton<String>>(
              find.byKey(NewSceneDialogKeys.volumeField),
            )
            .value,
        '第二卷 故乡',
      );
      await tester.tap(find.byKey(NewSceneDialogKeys.associateOutline));
      await tester.pump();
      expect(
        tester
            .widget<DropdownButton<String>>(
              find.byKey(NewSceneDialogKeys.volumeField),
            )
            .value,
        '第一卷 海港',
      );
      expect(
        tester
            .widget<CheckboxListTile>(find.byKey(NewSceneDialogKeys.pinOutline))
            .onChanged,
        isNull,
      );
      expect(find.text('需先勾选“关联细纲”'), findsOneWidget);
      await tester.tap(find.byKey(NewSceneDialogKeys.associateOutline));
      await tester.pump();
      expect(
        tester
            .widget<DropdownButton<String>>(
              find.byKey(NewSceneDialogKeys.volumeField),
            )
            .value,
        '第二卷 故乡',
      );
      await tester.tap(find.byKey(NewSceneDialogKeys.volumeField));
      await tester.pumpAndSettle();
      await tester.tap(find.text('第三卷 远行').last);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DropdownButton<String>>(
              find.byKey(NewSceneDialogKeys.volumeField),
            )
            .value,
        '第三卷 远行',
      );
      await tester.tap(find.byKey(NewSceneDialogKeys.associateOutline));
      await tester.pump();
      expect(
        tester
            .widget<DropdownButton<String>>(
              find.byKey(NewSceneDialogKeys.volumeField),
            )
            .value,
        '第三卷 远行',
      );
      await tester.tap(find.byKey(NewSceneDialogKeys.confirmButton));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.volumeTitle, '第三卷 远行');
      expect(result!.associateOutline, isFalse);
      expect(result!.pinOutline, isFalse);
      expect(result!.outlineNodeId, isNull);
    },
  );

  testWidgets(
    'chapter dialog syncs label prefix, strips old prefix and preserves scene suffix while validator blocks conflicts',
    (tester) async {
      await _setSurface(tester, const Size(1400, 1000));
      const openKey = ValueKey<String>('open-chapter-dialog');
      const labelKey = ValueKey<String>('chapter-label-field');
      const volumeKey = ValueKey<String>('chapter-volume-field');
      const customKey = ValueKey<String>('chapter-custom-volume-field');
      final confirmed = <SceneLocationDialogResult>[];
      await _pumpDialogHost(
        tester,
        openButtonKey: openKey,
        onOpen: (context) async {
          await showChapterDialog(
            context,
            initialValue: '第 3 章 / 场景 02',
            initialVolume: '第一卷 海港',
            volumeOptions: const ['第一卷 海港', '第二卷 故乡'],
            fieldKey: labelKey,
            volumeFieldKey: volumeKey,
            customVolumeFieldKey: customKey,
            validateLocation: (chapterLabel, volumeTitle) {
              if (volumeTitle == '第二卷 故乡' && chapterLabel == '第3章 / 场景 02') {
                return '该分卷下已有相同章节标签';
              }
              return null;
            },
            onConfirm: confirmed.add,
          );
        },
      );
      await _openDialog(tester, openKey);
      expect(find.text('编辑分卷与章节标签'), findsOneWidget);
      expect(find.textContaining('阅读模式边界文案'), findsNothing);
      expect(_fieldHasFocus(tester, find.byKey(labelKey)), isTrue);
      expect(
        tester.widget<DropdownButton<String>>(find.byKey(volumeKey)).value,
        '第一卷 海港',
      );
      await tester.enterText(find.byKey(labelKey), '第二卷 故乡 · 第3章 / 场景 02');
      await tester.pump();
      expect(
        tester.widget<DropdownButton<String>>(find.byKey(volumeKey)).value,
        '第二卷 故乡',
      );
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(find.text('该分卷下已有相同章节标签'), findsOneWidget);
      expect(confirmed, isEmpty);
      expect(find.text('编辑分卷与章节标签'), findsOneWidget);
      await tester.tap(find.byKey(volumeKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('第一卷 海港').last);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byKey(labelKey)).controller!.text,
        '第3章 / 场景 02',
      );
      expect(
        tester.widget<DropdownButton<String>>(find.byKey(volumeKey)).value,
        '第一卷 海港',
      );
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(confirmed, hasLength(1));
      expect(confirmed.single.chapterLabel, '第3章 / 场景 02');
      expect(confirmed.single.volumeTitle, '第一卷 海港');
    },
  );

  testWidgets(
    'chapter dialog blocks empty custom volume and saves with Enter',
    (tester) async {
      await _setSurface(tester, const Size(1400, 1000));
      const openKey = ValueKey<String>('open-chapter-dialog');
      const labelKey = ValueKey<String>('chapter-label-field');
      const volumeKey = ValueKey<String>('chapter-volume-field');
      const customKey = ValueKey<String>('chapter-custom-volume-field');
      final confirmed = <SceneLocationDialogResult>[];
      await _pumpDialogHost(
        tester,
        openButtonKey: openKey,
        onOpen: (context) async {
          await showChapterDialog(
            context,
            initialValue: '第 4 章',
            initialVolume: '',
            volumeOptions: const ['第一卷 海港'],
            fieldKey: labelKey,
            volumeFieldKey: volumeKey,
            customVolumeFieldKey: customKey,
            onConfirm: confirmed.add,
          );
        },
      );
      await _openDialog(tester, openKey);
      expect(_fieldHasFocus(tester, find.byKey(labelKey)), isTrue);
      await tester.tap(find.byKey(volumeKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('新建分卷…').last);
      await tester.pumpAndSettle();
      final customField = find.byKey(customKey);
      expect(_fieldHasFocus(tester, customField), isTrue);
      expect(find.text('请输入分卷名称，或选择“未分卷”。'), findsOneWidget);
      final saveButton = find.widgetWithText(FilledButton, '保存');
      expect(tester.widget<FilledButton>(saveButton).onPressed, isNull);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('编辑分卷与章节标签'), findsOneWidget);
      expect(confirmed, isEmpty);
      await tester.enterText(customField, '第二卷 故乡');
      await tester.pump();
      expect(find.text('请输入分卷名称，或选择“未分卷”。'), findsNothing);
      expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(confirmed, hasLength(1));
      expect(confirmed.single.chapterLabel, '第 4 章');
      expect(confirmed.single.volumeTitle, '第二卷 故乡');

      await _openDialog(tester, openKey);
      await tester.enterText(find.byKey(labelKey), '第 5 章');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(confirmed, hasLength(2));
      expect(confirmed.last.chapterLabel, '第 5 章');
      expect(confirmed.last.volumeTitle, isEmpty);
    },
  );

  testWidgets(
    'new scene dialog blocks submit on location conflict and allows submit after fix',
    (tester) async {
      await _setSurface(tester, const Size(1400, 1000));
      const openKey = ValueKey<String>('open-new-scene');
      const titleKey = ValueKey<String>('new-scene-title-field');
      NewSceneDialogResult? result;
      final calls = <List<Object?>>[];
      await _pumpDialogHost(
        tester,
        openButtonKey: openKey,
        onOpen: (context) async {
          result = await showNewSceneDialog(
            context,
            volumeOptions: const ['第一卷 海港', '第二卷 故乡', '第三卷 远行'],
            initialVolume: '第一卷 海港',
            matchOutlineCandidates: (_) => const [
              ChapterOutlineMatch(
                title: '第3章 家书',
                body: '上篇线索。',
                nodeId: 'outline-0',
                groupPath: '第二卷 故乡 / 上篇',
                volumeTitle: '第二卷 故乡',
              ),
              ChapterOutlineMatch(
                title: '第3章 家书',
                body: '下篇线索。',
                nodeId: 'outline-1',
                groupPath: '第三卷 远行 / 下篇',
                volumeTitle: '第三卷 远行',
              ),
            ],
            validateNewScene:
                (title, volumeTitle, associateOutline, outlineNodeId) {
                  calls.add([
                    title,
                    volumeTitle,
                    associateOutline,
                    outlineNodeId,
                  ]);
                  if (title == '第3章 家书' && volumeTitle == '第二卷 故乡') {
                    return '章节位置冲突：请调整所属分卷或章节标题。';
                  }
                  return null;
                },
            fieldKey: titleKey,
          );
        },
      );
      await _openDialog(tester, openKey);
      await tester.enterText(find.byKey(titleKey), '第3章 家书');
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('new-scene-outline-candidate-0')),
      );
      await tester.pump();
      await tester.tap(find.byKey(NewSceneDialogKeys.confirmButton));
      await tester.pumpAndSettle();
      expect(find.byKey(NewSceneDialogKeys.locationError), findsOneWidget);
      expect(find.text('章节位置冲突：请调整所属分卷或章节标题。'), findsOneWidget);
      expect(find.byKey(NewSceneDialogKeys.confirmButton), findsOneWidget);
      expect(result, isNull);
      expect(calls.last, ['第3章 家书', '第二卷 故乡', true, 'outline-0']);
      await tester.tap(find.byKey(NewSceneDialogKeys.volumeField));
      await tester.pumpAndSettle();
      await tester.tap(find.text('第一卷 海港').last);
      await tester.pumpAndSettle();
      expect(find.byKey(NewSceneDialogKeys.locationError), findsNothing);
      await tester.tap(find.byKey(NewSceneDialogKeys.confirmButton));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.volumeTitle, '第一卷 海港');
      expect(result!.associateOutline, isTrue);
      expect(result!.outlineNodeId, 'outline-0');
    },
  );

  testWidgets(
    'new scene dialog clears location error when title, candidate or association changes',
    (tester) async {
      await _setSurface(tester, const Size(1400, 1000));
      const openKey = ValueKey<String>('open-new-scene');
      const titleKey = ValueKey<String>('new-scene-title-field');
      await _pumpDialogHost(
        tester,
        openButtonKey: openKey,
        onOpen: (context) async {
          await showNewSceneDialog(
            context,
            volumeOptions: const ['第一卷 海港', '第二卷 故乡', '第三卷 远行'],
            initialVolume: '第一卷 海港',
            matchOutlineCandidates: (_) => const [
              ChapterOutlineMatch(
                title: '第3章 家书',
                body: '上篇线索。',
                nodeId: 'outline-0',
                groupPath: '第二卷 故乡 / 上篇',
                volumeTitle: '第二卷 故乡',
              ),
              ChapterOutlineMatch(
                title: '第3章 家书',
                body: '下篇线索。',
                nodeId: 'outline-1',
                groupPath: '第三卷 远行 / 下篇',
                volumeTitle: '第三卷 远行',
              ),
            ],
            validateNewScene:
                (title, volumeTitle, associateOutline, outlineNodeId) =>
                    '章节位置冲突：请调整所属分卷或章节标题。',
            fieldKey: titleKey,
          );
        },
      );
      await _openDialog(tester, openKey);
      await tester.enterText(find.byKey(titleKey), '第3章 家书');
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('new-scene-outline-candidate-0')),
      );
      await tester.pump();
      await tester.tap(find.byKey(NewSceneDialogKeys.confirmButton));
      await tester.pumpAndSettle();
      expect(find.byKey(NewSceneDialogKeys.locationError), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('new-scene-outline-candidate-1')),
      );
      await tester.pump();
      expect(find.byKey(NewSceneDialogKeys.locationError), findsNothing);
      await tester.tap(find.byKey(NewSceneDialogKeys.confirmButton));
      await tester.pumpAndSettle();
      expect(find.byKey(NewSceneDialogKeys.locationError), findsOneWidget);
      await tester.tap(find.byKey(NewSceneDialogKeys.associateOutline));
      await tester.pump();
      expect(find.byKey(NewSceneDialogKeys.locationError), findsNothing);
      await tester.tap(find.byKey(NewSceneDialogKeys.confirmButton));
      await tester.pumpAndSettle();
      expect(find.byKey(NewSceneDialogKeys.locationError), findsOneWidget);
      await tester.enterText(find.byKey(titleKey), '第4章 新章');
      await tester.pump();
      expect(find.byKey(NewSceneDialogKeys.locationError), findsNothing);
    },
  );

  testWidgets(
    'new scene dialog matches normalized volume keys without duplicate options',
    (tester) async {
      await _setSurface(tester, const Size(1400, 1000));
      const openKey = ValueKey<String>('open-new-scene');
      const titleKey = ValueKey<String>('new-scene-title-field');
      NewSceneDialogResult? result;
      await _pumpDialogHost(
        tester,
        openButtonKey: openKey,
        onOpen: (context) async {
          result = await showNewSceneDialog(
            context,
            volumeOptions: const ['第三卷 七号坏批', '第3卷 七号坏批', '第一卷 海港'],
            initialVolume: '第3卷 七号坏批',
            matchOutlineCandidates: (_) => const [],
            fieldKey: titleKey,
          );
        },
      );
      await _openDialog(tester, openKey);
      final dropdown = tester.widget<DropdownButton<String>>(
        find.byKey(NewSceneDialogKeys.volumeField),
      );
      expect(dropdown.value, '第三卷 七号坏批');
      expect(dropdown.items!.map((item) => item.value).toList(), [
        '',
        '第三卷 七号坏批',
        '第一卷 海港',
        sceneVolumeCustomOption,
      ]);
      await tester.enterText(find.byKey(titleKey), '第3章 家书');
      await tester.pump();
      await tester.tap(find.byKey(NewSceneDialogKeys.confirmButton));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.volumeTitle, '第三卷 七号坏批');
    },
  );

  testWidgets(
    'chapter dialog matches normalized volume keys and keeps readable option',
    (tester) async {
      await _setSurface(tester, const Size(1400, 1000));
      const openKey = ValueKey<String>('open-chapter-dialog');
      const labelKey = ValueKey<String>('chapter-label-field');
      const volumeKey = ValueKey<String>('chapter-volume-field');
      const customKey = ValueKey<String>('chapter-custom-volume-field');
      final confirmed = <SceneLocationDialogResult>[];
      await _pumpDialogHost(
        tester,
        openButtonKey: openKey,
        onOpen: (context) async {
          await showChapterDialog(
            context,
            initialValue: '第 3 章',
            initialVolume: '第3卷 七号坏批',
            volumeOptions: const ['第三卷 七号坏批', '第3卷 七号坏批', '第一卷 海港'],
            fieldKey: labelKey,
            volumeFieldKey: volumeKey,
            customVolumeFieldKey: customKey,
            onConfirm: confirmed.add,
          );
        },
      );
      await _openDialog(tester, openKey);
      final dropdown = tester.widget<DropdownButton<String>>(
        find.byKey(volumeKey),
      );
      expect(dropdown.value, '第三卷 七号坏批');
      expect(dropdown.items!.map((item) => item.value).toList(), [
        '',
        '第三卷 七号坏批',
        '第一卷 海港',
        sceneVolumeCustomOption,
      ]);
      expect(find.byKey(customKey), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(confirmed, hasLength(1));
      expect(confirmed.single.chapterLabel, '第 3 章');
      expect(confirmed.single.volumeTitle, '第三卷 七号坏批');
    },
  );

  testWidgets(
    'scene management page passes initial volume and conflict validator to chapter dialog',
    (tester) async {
      await _setSurface(tester, const Size(1400, 1000));
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '位置校验');
      workspace.createScene('场景一', volumeTitle: '第二卷 故乡');
      workspace.updateCurrentSceneChapterLabel('第 1 章');
      workspace.createScene('场景二', volumeTitle: '第二卷 故乡');
      workspace.updateCurrentSceneChapterLabel('第 2 章');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [serviceRegistryProvider.overrideWithValue(registry)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const SceneManagementPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(SceneManagementPage.chapterLabelButtonKey));
      await tester.pumpAndSettle();
      expect(find.byType(DesktopModalDialog), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(DesktopModalDialog),
          matching: find.text('编辑分卷与章节标签'),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<DropdownButton<String>>(
              find.byKey(SceneManagementPage.volumeFieldKey),
            )
            .value,
        '第二卷 故乡',
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(SceneManagementPage.chapterLabelFieldKey),
            )
            .controller!
            .text,
        '第 2 章',
      );
      await tester.enterText(
        find.byKey(SceneManagementPage.chapterLabelFieldKey),
        '第 1 章',
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(find.textContaining('章节位置冲突'), findsOneWidget);
      expect(find.byType(DesktopModalDialog), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(DesktopModalDialog),
          matching: find.text('编辑分卷与章节标签'),
        ),
        findsOneWidget,
      );
      expect(workspace.currentScene.chapterLabel, '第 2 章 / 场景 01');
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(SceneManagementPage.newSceneButtonKey));
      await tester.pumpAndSettle();
      expect(find.byType(DesktopModalDialog), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(DesktopModalDialog),
          matching: find.text('新建章节'),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<DropdownButton<String>>(
              find.byKey(NewSceneDialogKeys.volumeField),
            )
            .value,
        '第二卷 故乡',
      );
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('scene dialog fields expose their labels to semantics', (
    tester,
  ) async {
    await _setSurface(tester, const Size(1400, 1000));
    final handle = tester.ensureSemantics();
    const openKey = ValueKey<String>('open-new-scene');
    await _pumpDialogHost(
      tester,
      openButtonKey: openKey,
      onOpen: (context) async {
        await showNewSceneDialog(
          context,
          matchOutlineCandidates: (_) => const [],
          fieldKey: const ValueKey<String>('new-scene-title-field'),
        );
      },
    );
    await _openDialog(tester, openKey);
    expect(find.bySemanticsLabel(RegExp(r'^章节标题')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^所属分卷')), findsOneWidget);
    handle.dispose();
  });
}

bool _fieldHasFocus(WidgetTester tester, Finder fieldFinder) {
  final editable = find.descendant(
    of: fieldFinder,
    matching: find.byType(EditableText),
  );
  return tester.widget<EditableText>(editable).focusNode.hasFocus;
}

Future<void> _setSurface(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _openDialog(WidgetTester tester, Key openButtonKey) async {
  await tester.tap(find.byKey(openButtonKey));
  await tester.pumpAndSettle();
}

Future<void> _pumpDialogHost(
  WidgetTester tester, {
  required Future<void> Function(BuildContext context) onOpen,
  required Key openButtonKey,
  double textScale = 1.0,
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child ?? const SizedBox.shrink(),
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => MaterialButton(
            key: openButtonKey,
            onPressed: () => onOpen(context),
            child: const Text('打开弹窗'),
          ),
        ),
      ),
    ),
  );
}

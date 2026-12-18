import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/workbench/editor/workbench_editor_view.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_shell_page.dart';

import 'test_support/test_registry.dart';

void main() {
  testWidgets(
    'opening project through route places caret and scroll at start',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      workspace.createProject(projectName: '旧作');
      final firstProject = workspace.currentProjectOrNull!;
      workspace.createScene('第一章');
      await draft.updateTextAndPersist(
        List.generate(80, (index) => '旧作正文第${index + 1}段。').join('\n\n'),
      );
      workspace.createProject(projectName: '另一部');
      workspace.createScene('第一章');
      await draft.updateTextAndPersist('另一部正文。');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [serviceRegistryProvider.overrideWithValue(registry)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  key: const ValueKey<String>('open-workbench'),
                  onPressed: () {
                    workspace.openProject(firstProject.id);
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const WorkbenchShellPage(),
                      ),
                    );
                  },
                  child: const Text('打开工作台'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey<String>('open-workbench')));
      await tester.pump();
      await tester.pumpAndSettle();
      final editor = tester.widget<WorkbenchEditor>(
        find.byType(WorkbenchEditor),
      );
      expect(editor.controller.selection.baseOffset, 0);
      expect(editor.scrollController.offset, 0);
      expect(editor.focusNode.hasFocus, isTrue);
    },
  );
}

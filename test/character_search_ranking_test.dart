import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/characters/presentation/character_library_components.dart';
import 'package:novel_writer/features/characters/presentation/character_library_page.dart';

import 'test_support/test_registry.dart';

void main() {
  test(
    'ranks character search matches by name, alias, name substring and profile',
    () {
      const exact = CharacterRecord(id: 'exact', name: '周烬');
      const alias = CharacterRecord(id: 'alias', name: '笑面虎（周烬 / 烬哥）');
      const partial = CharacterRecord(id: 'partial', name: '周烬明');
      const profile = CharacterRecord(
        id: 'profile',
        name: '无生老母',
        role: '千面诡神',
        summary: '她认识周烬。',
      );
      const unrelated = CharacterRecord(id: 'other', name: '林小满');

      expect(characterSearchMatchRank(exact, '周烬'), 0);
      expect(characterSearchMatchRank(alias, '周烬'), 1);
      expect(characterSearchMatchRank(alias, '烬哥'), 1);
      expect(characterSearchMatchRank(partial, '周烬'), 2);
      expect(characterSearchMatchRank(profile, '周烬'), 3);
      expect(characterSearchMatchRank(unrelated, '周烬'), 4);
      expect(characterSearchMatchRank(exact, ' 周烬 '), 0);
    },
  );

  testWidgets(
    'orders search results with exact names before alias and profile matches',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '搜索排序');
      workspace.createCharacter(name: '无生老母', role: '千面诡神', summary: '她认识周烬。');
      workspace.createCharacter(name: '周烬明', role: '学徒', summary: '名字包含关键词。');
      workspace.createCharacter(
        name: '笑面虎（周烬）',
        role: '账房',
        summary: '别名包含关键词。',
      );
      workspace.createCharacter(name: '周烬', role: '师父', summary: '姓名完全匹配。');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [serviceRegistryProvider.overrideWithValue(registry)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const CharacterLibraryPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(CharacterLibraryPage.searchFieldKey),
        '周烬',
      );
      await tester.pump();

      final labels = tester
          .widgetList<CharacterListButton>(find.byType(CharacterListButton))
          .map((button) => button.label)
          .toList();
      expect(labels, ['周烬', '笑面虎（周烬）', '周烬明', '无生老母']);
    },
  );
}

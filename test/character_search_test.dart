import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/domain/character_search.dart';
import 'package:novel_writer/domain/workspace_models.dart';

void main() {
  test(
    'character search ranks exact name, alias, name partial and profile',
    () {
      const characters = [
        CharacterRecord(
          id: 'profile',
          name: '周十',
          role: '账房',
          summary: '与林舟在码头相识。',
        ),
        CharacterRecord(id: 'partial', name: '林舟舟'),
        CharacterRecord(id: 'alias', name: '林舟（阿舟/舟哥）', role: '船工'),
        CharacterRecord(id: 'exact', name: '林舟'),
      ];

      expect(characterAliases(characters[2]), ['阿舟', '舟哥']);
      expect(filterCharactersByQuery(characters, '林舟').map((c) => c.id), [
        'exact',
        'partial',
        'alias',
        'profile',
      ]);
      expect(filterCharactersByQuery(characters, '阿舟').map((c) => c.id), [
        'alias',
      ]);
      expect(filterCharactersByQuery(characters, '舟哥').map((c) => c.id), [
        'alias',
      ]);
      expect(filterCharactersByQuery(characters, '码头').map((c) => c.id), [
        'profile',
      ]);
      expect(filterCharactersByQuery(characters, '不存在'), isEmpty);
      expect(filterCharactersByQuery(characters, '  ').map((c) => c.id), [
        'profile',
        'partial',
        'alias',
        'exact',
      ]);
    },
  );
}

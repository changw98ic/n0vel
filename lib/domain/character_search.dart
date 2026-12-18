import 'workspace_models.dart';

/// 从人物姓名中的括号内容提取别名，如「林舟（阿舟/舟哥）」→「阿舟」「舟哥」。
List<String> characterAliases(CharacterRecord character) {
  final aliases = <String>[];
  for (final match in RegExp(
    r'[（(【\[《]([^（）()【】\[\]《》]+)[）)】\]》]',
  ).allMatches(character.name)) {
    final raw = match.group(1)!;
    for (final part in raw.split(RegExp(r'[/／、,，·•|｜]'))) {
      final normalized = part.trim().toLowerCase();
      if (normalized.isNotEmpty) aliases.add(normalized);
    }
  }
  return aliases;
}

/// 人物搜索相关度：姓名完全匹配 → 别名完全匹配 → 姓名包含 → 资料正文包含。
int characterSearchMatchRank(CharacterRecord character, String query) {
  final normalizedQuery = query.trim().toLowerCase();
  if (normalizedQuery.isEmpty) return 0;
  final name = character.name.trim().toLowerCase();
  if (name == normalizedQuery) return 0;
  if (characterAliases(character).contains(normalizedQuery)) return 1;
  if (name.contains(normalizedQuery)) return 2;
  final profile = [
    character.role,
    character.need,
    character.note,
    character.summary,
    character.referenceSummary,
  ].join(' ').toLowerCase();
  if (profile.contains(normalizedQuery)) return 3;
  return 4;
}

/// 按相关度筛选并排序人物；空查询保持原顺序。
List<CharacterRecord> filterCharactersByQuery(
  Iterable<CharacterRecord> characters,
  String query,
) {
  if (query.trim().isEmpty) return List<CharacterRecord>.of(characters);
  final matches = <({int index, CharacterRecord character, int rank})>[];
  var index = 0;
  for (final character in characters) {
    final rank = characterSearchMatchRank(character, query);
    if (rank < 4) {
      matches.add((index: index, character: character, rank: rank));
    }
    index++;
  }
  matches.sort((a, b) {
    final rankCompare = a.rank.compareTo(b.rank);
    return rankCompare != 0 ? rankCompare : a.index.compareTo(b.index);
  });
  return [for (final match in matches) match.character];
}

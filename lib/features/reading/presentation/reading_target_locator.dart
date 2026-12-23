/// 阅读目标在正文中的命中位置。
class ReadingTargetMatch {
  const ReadingTargetMatch({required this.offset, required this.text});

  /// 命中文本在原文中的 UTF-16 偏移。
  final int offset;

  /// 原文中实际命中的文本。
  final String text;
}

/// 在正文中定位搜索命中位置。
///
/// 优先校验传入的偏移，其次匹配摘要中的命中文本，最后按查询词及
/// 全文搜索使用的 CJK 二元组回退定位。
ReadingTargetMatch? locateReadingTarget({
  required String text,
  String? query,
  String? matchText,
  int? preferredOffset,
}) {
  if (text.isEmpty) return null;

  final trimmedMatch = matchText?.trim() ?? '';
  final trimmedQuery = query?.trim() ?? '';

  final expected = trimmedMatch.isNotEmpty ? trimmedMatch : trimmedQuery;
  if (preferredOffset != null && expected.isNotEmpty) {
    final end = preferredOffset + expected.length;
    if (preferredOffset >= 0 &&
        end <= text.length &&
        text.substring(preferredOffset, end).toLowerCase() ==
            expected.toLowerCase()) {
      return ReadingTargetMatch(
        offset: preferredOffset,
        text: text.substring(preferredOffset, end),
      );
    }
  }

  if (trimmedMatch.isNotEmpty) {
    final located = _findMatch(text, trimmedMatch);
    if (located != null) return located;
  }

  if (trimmedQuery.isNotEmpty) {
    final wholeQuery = _findMatch(text, trimmedQuery);
    if (wholeQuery != null) return wholeQuery;
    for (final fragment in readingTargetQueryFragments(trimmedQuery)) {
      final located = _findMatch(text, fragment);
      if (located != null) return located;
    }
  }

  return null;
}

/// 将查询词拆成可用于正文定位的片段，CJK 连续文本按二元组拆分。
List<String> readingTargetQueryFragments(String query) {
  final fragments = <String>[];
  final seen = <String>{};
  final terms = RegExp(r'[\p{L}\p{N}_-]+', unicode: true)
      .allMatches(query)
      .map((match) => match.group(0)!.trim())
      .where((term) => term.isNotEmpty);
  for (final term in terms) {
    if (seen.add(term)) fragments.add(term);
    final runes = term.runes.toList();
    var index = 0;
    while (index < runes.length) {
      if (!_isCjk(runes[index])) {
        index += 1;
        continue;
      }
      final start = index;
      while (index + 1 < runes.length && _isCjk(runes[index + 1])) {
        index += 1;
      }
      final run = runes.sublist(start, index + 1);
      if (run.length <= 2) {
        final fragment = String.fromCharCodes(run);
        if (seen.add(fragment)) fragments.add(fragment);
      } else {
        for (var offset = 0; offset < run.length - 1; offset += 1) {
          final fragment = String.fromCharCodes(
            run.sublist(offset, offset + 2),
          );
          if (seen.add(fragment)) fragments.add(fragment);
        }
      }
      index += 1;
    }
  }
  return fragments;
}

ReadingTargetMatch? _findMatch(String text, String needle) {
  final exactIndex = text.indexOf(needle);
  if (exactIndex >= 0) {
    return ReadingTargetMatch(offset: exactIndex, text: needle);
  }
  final match = RegExp(
    RegExp.escape(needle),
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) return null;
  return ReadingTargetMatch(
    offset: match.start,
    text: text.substring(match.start, match.end),
  );
}

bool _isCjk(int rune) {
  return (rune >= 0x4E00 && rune <= 0x9FFF) ||
      (rune >= 0x3400 && rune <= 0x4DBF) ||
      (rune >= 0x3040 && rune <= 0x309F) ||
      (rune >= 0x30A0 && rune <= 0x30FF) ||
      (rune >= 0xAC00 && rune <= 0xD7AF);
}

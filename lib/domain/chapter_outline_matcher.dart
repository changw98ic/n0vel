import 'workspace_models.dart';

/// A detailed outline entry matched to a chapter title.
class ChapterOutlineMatch {
  const ChapterOutlineMatch({
    required this.title,
    required this.body,
    this.nodeId,
  });

  final String title;
  final String body;
  final String? nodeId;
}

/// Extracts the readable outline body from a `细纲` world node, dropping the
/// app-managed grouping metadata lines.
String detailedOutlineBody(WorldNodeRecord node) {
  final lines = node.summary.replaceAll('\r\n', '\n').split('\n');
  final bodyLines = <String>[];
  for (final line in lines) {
    final trimmed = line.trim();
    if (trimmed.startsWith('- 分组说明：')) break;
    if (trimmed.startsWith('- 分组：')) continue;
    bodyLines.add(line);
  }
  final body = bodyLines.join('\n').trim();
  if (body.isNotEmpty) return body;
  final detail = node.detail.trim();
  if (detail.isNotEmpty) return detail;
  final ruleSummary = node.ruleSummary.trim();
  if (ruleSummary.isNotEmpty) return ruleSummary;
  return '';
}

/// Finds the detailed outline entry that matches [title] when the match is
/// unambiguous.
ChapterOutlineMatch? matchDetailedOutlineTitle({
  required String title,
  required List<WorldNodeRecord> worldNodes,
}) {
  final target = _TitleSignature.parse(title);
  if (target.normalized.isEmpty && target.chapterNumber == null) {
    return null;
  }
  final ranked = <({int rank, WorldNodeRecord node})>[];
  for (final node in worldNodes) {
    if (node.type.trim() != '细纲') continue;
    final candidate = _TitleSignature.parse(node.title);
    final rank = target.matchRank(candidate);
    if (rank != null) {
      ranked.add((rank: rank, node: node));
    }
  }
  if (ranked.isEmpty) return null;
  ranked.sort((a, b) => a.rank.compareTo(b.rank));
  final bestRank = ranked.first.rank;
  final best = [
    for (final entry in ranked)
      if (entry.rank == bestRank) entry.node,
  ];
  if (best.length != 1) return null;
  final node = best.single;
  final nodeId = node.id.trim();
  return ChapterOutlineMatch(
    title: node.title,
    body: detailedOutlineBody(node),
    nodeId: nodeId.isEmpty ? null : nodeId,
  );
}

/// Finds the outline entry associated with [scene], preferring an explicitly
/// pinned node, then scene links, then a unique title match.
WorldNodeRecord? detailedOutlineNodeForScene({
  required SceneRecord scene,
  required List<WorldNodeRecord> worldNodes,
  String? pinnedNodeId,
}) {
  final detailedOutlines = [
    for (final node in worldNodes)
      if (node.type.trim() == '细纲') node,
  ];
  if (detailedOutlines.isEmpty) return null;
  WorldNodeRecord? byId(String? id) {
    final trimmed = id?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    for (final node in detailedOutlines) {
      if (node.id.trim() == trimmed) return node;
    }
    return null;
  }

  final pinned = byId(pinnedNodeId);
  if (pinned != null) return pinned;

  final linked = [
    for (final node in detailedOutlines)
      if (node.linkedSceneIds.contains(scene.id)) node,
  ];
  if (linked.length == 1) return linked.single;
  if (linked.length > 1) {
    final titleMatch = matchDetailedOutlineTitle(
      title: scene.title,
      worldNodes: linked,
    );
    if (titleMatch?.nodeId != null) {
      final matched = byId(titleMatch!.nodeId);
      if (matched != null) return matched;
    }
    return linked.first;
  }

  final titleMatch = matchDetailedOutlineTitle(
    title: scene.title,
    worldNodes: detailedOutlines,
  );
  return titleMatch == null ? null : byId(titleMatch.nodeId);
}

class _TitleSignature {
  const _TitleSignature({
    required this.normalized,
    required this.chapterNumber,
    required this.remainder,
  });

  final String normalized;
  final int? chapterNumber;
  final String remainder;

  static final RegExp _chapterPrefix = RegExp(
    r'^第\s*([零〇○一二三四五六七八九十百千万两0-9]+)\s*[章回节卷](.*)$',
  );
  static final RegExp _chapterEnglishPrefix = RegExp(
    r'^chapter\s*([0-9]+)(.*)$',
    caseSensitive: false,
  );

  factory _TitleSignature.parse(String raw) {
    final trimmed = raw.trim();
    final compact = _normalize(trimmed);
    final chineseMatch = _chapterPrefix.firstMatch(trimmed);
    if (chineseMatch != null) {
      final numberText = chineseMatch.group(1) ?? '';
      return _TitleSignature(
        normalized: compact,
        chapterNumber: _parseChapterNumber(numberText),
        remainder: _normalize(chineseMatch.group(2) ?? ''),
      );
    }
    final englishMatch = _chapterEnglishPrefix.firstMatch(
      trimmed.replaceAll(RegExp(r'\s+'), ' '),
    );
    if (englishMatch != null) {
      return _TitleSignature(
        normalized: compact,
        chapterNumber: int.tryParse(englishMatch.group(1) ?? ''),
        remainder: _normalize(englishMatch.group(2) ?? ''),
      );
    }
    return _TitleSignature(
      normalized: compact,
      chapterNumber: null,
      remainder: compact,
    );
  }

  int? matchRank(_TitleSignature other) {
    if (normalized.isNotEmpty && normalized == other.normalized) {
      return 0;
    }
    if (chapterNumber != null &&
        other.chapterNumber != null &&
        chapterNumber == other.chapterNumber) {
      if (remainder.isEmpty ||
          other.remainder.isEmpty ||
          remainder == other.remainder) {
        return 1;
      }
      return null;
    }
    if (remainder.isNotEmpty &&
        remainder == other.remainder &&
        (chapterNumber == null || other.chapterNumber == null)) {
      return 2;
    }
    return null;
  }

  static String _normalize(String raw) {
    var value = raw.toLowerCase();
    value = value.replaceAll(RegExp(r'[\s　]+'), '');
    value = value.replaceAll(
      RegExp(r'''[·•.,，。:：;；!！?？、'"“”‘’()（）\[\]【】《》<>〈〉\-—_/\\|｜]+'''),
      '',
    );
    return value;
  }

  static int? _parseChapterNumber(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final direct = int.tryParse(trimmed);
    if (direct != null) return direct;
    const digits = <String, int>{
      '零': 0,
      '〇': 0,
      '○': 0,
      '一': 1,
      '二': 2,
      '两': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '七': 7,
      '八': 8,
      '九': 9,
    };
    const units = <String, int>{'十': 10, '百': 100, '千': 1000};
    var total = 0;
    var section = 0;
    var current = 0;
    for (final rune in trimmed.runes) {
      final char = String.fromCharCode(rune);
      final digit = digits[char];
      if (digit != null) {
        current = digit;
        continue;
      }
      final unit = units[char];
      if (unit != null) {
        if (current == 0 && unit == 10) current = 1;
        section += current * unit;
        current = 0;
        continue;
      }
      if (char == '万') {
        total = (total + section + current) * 10000;
        section = 0;
        current = 0;
        continue;
      }
      return null;
    }
    final value = total + section + current;
    return value == 0 && !trimmed.contains('零') && !trimmed.contains('〇')
        ? null
        : value;
  }
}

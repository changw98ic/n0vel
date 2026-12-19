import 'workspace_models.dart';

/// A detailed outline entry matched to a chapter title.
class ChapterOutlineMatch {
  const ChapterOutlineMatch({
    required this.title,
    required this.body,
    this.nodeId,
    this.groupPath = '',
    this.volumeTitle = '',
  });

  final String title;
  final String body;
  final String? nodeId;
  final String groupPath;
  final String volumeTitle;
}

String detailedOutlineGroupPath(WorldNodeRecord node) {
  for (final line in node.summary.replaceAll('\r\n', '\n').split('\n')) {
    final trimmed = line.trim();
    if (trimmed.startsWith('- 分组：')) {
      final value = trimmed.substring('- 分组：'.length).trim();
      if (value.isNotEmpty) return value;
    }
  }
  return '';
}

String _volumeTitleFromGroupPath(String groupPath) {
  for (final segment in groupPath.split(RegExp(r'\s*/\s*'))) {
    final trimmed = segment.trim();
    if (trimmed.isNotEmpty && looksLikeSceneVolumeTitle(trimmed)) {
      return trimmed;
    }
  }
  return '';
}

String detailedOutlineVolumeTitle(WorldNodeRecord node) =>
    _volumeTitleFromGroupPath(detailedOutlineGroupPath(node));

List<String> detailedOutlineVolumeTitles(Iterable<WorldNodeRecord> worldNodes) {
  final volumes = <String>[];
  final seenKeys = <String>{};
  for (final node in worldNodes) {
    if (node.type.trim() != '细纲') continue;
    final volume = detailedOutlineVolumeTitle(node);
    if (volume.isNotEmpty && seenKeys.add(sceneVolumeKey(volume))) {
      volumes.add(volume);
    }
  }
  return volumes;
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

List<ChapterOutlineMatch> matchDetailedOutlineCandidates({
  required String title,
  required List<WorldNodeRecord> worldNodes,
}) {
  final target = _TitleSignature.parse(title);
  if (target.normalized.isEmpty && target.chapterNumber == null) {
    return const [];
  }
  int? bestRank;
  final bestNodes = <WorldNodeRecord>[];
  for (final node in worldNodes) {
    if (node.type.trim() != '细纲') continue;
    final candidate = _TitleSignature.parse(node.title);
    final rank = target.matchRank(candidate);
    if (rank == null) continue;
    if (bestRank == null || rank < bestRank) {
      bestRank = rank;
      bestNodes
        ..clear()
        ..add(node);
    } else if (rank == bestRank) {
      bestNodes.add(node);
    }
  }
  return [for (final node in bestNodes) _outlineMatchFromNode(node)];
}

ChapterOutlineMatch _outlineMatchFromNode(WorldNodeRecord node) {
  final nodeId = node.id.trim();
  final groupPath = detailedOutlineGroupPath(node);
  return ChapterOutlineMatch(
    title: node.title,
    body: detailedOutlineBody(node),
    nodeId: nodeId.isEmpty ? null : nodeId,
    groupPath: groupPath,
    volumeTitle: _volumeTitleFromGroupPath(groupPath),
  );
}

ChapterOutlineMatch? detailedOutlineMatchForNodeId({
  required String nodeId,
  required List<WorldNodeRecord> worldNodes,
}) {
  final trimmedId = nodeId.trim();
  if (trimmedId.isEmpty) return null;
  for (final node in worldNodes) {
    if (node.type.trim() != '细纲') continue;
    if (node.id.trim() != trimmedId) continue;
    return _outlineMatchFromNode(node);
  }
  return null;
}

/// Finds the detailed outline entry that matches [title] when the match is
/// unambiguous.
ChapterOutlineMatch? matchDetailedOutlineTitle({
  required String title,
  required List<WorldNodeRecord> worldNodes,
}) {
  final candidates = matchDetailedOutlineCandidates(
    title: title,
    worldNodes: worldNodes,
  );
  return candidates.length == 1 ? candidates.single : null;
}

/// Finds the outline entry associated with [scene] by pinned node or scene links.
WorldNodeRecord? detailedOutlineNodeForScene({
  required SceneRecord scene,
  required List<WorldNodeRecord> worldNodes,
  required String? pinnedNodeId,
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

  return null;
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
        chapterNumber: parseSceneChapterNumber(numberText),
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
}

class ReadingSceneDocument {
  const ReadingSceneDocument({
    required this.sceneId,
    required this.locationLabel,
    required this.text,
  });

  final String sceneId;
  final String locationLabel;
  final String text;
}

class ReadingSessionData {
  const ReadingSessionData({
    required this.projectTitle,
    required this.initialSceneId,
    required this.documents,
    this.targetOffset,
    this.targetMatchText,
    this.targetQuery,
  });

  final String projectTitle;
  final String initialSceneId;
  final List<ReadingSceneDocument> documents;

  /// 搜索结果命中位置在初始场景原文中的 UTF-16 偏移。
  final int? targetOffset;

  /// 搜索命中的原始文本，用于高亮和偏移失效时回退定位。
  final String? targetMatchText;

  /// 触发定位的搜索关键词，用于按文本回退定位。
  final String? targetQuery;

  String get signature => [
    projectTitle,
    initialSceneId,
    for (final document in documents)
      '${document.sceneId}:${document.locationLabel}:${document.text}',
    if (targetOffset != null || targetMatchText != null || targetQuery != null)
      'target:${targetOffset ?? ''}:${targetMatchText ?? ''}:${targetQuery ?? ''}',
  ].join('|');
}

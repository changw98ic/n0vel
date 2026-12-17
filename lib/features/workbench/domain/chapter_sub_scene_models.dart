import 'review_anchor.dart';

enum SubSceneReviewCategory {
  sentenceChinese('逐句中文'),
  dialogue('对白'),
  action('动作'),
  firstReading('初读理解'),
  modelOpinion('模型意见');

  const SubSceneReviewCategory(this.label);

  final String label;
}

final class SubSceneReviewEntry {
  const SubSceneReviewEntry({
    required this.id,
    required this.subSceneId,
    required this.sceneScopeId,
    required this.category,
    required this.reviewer,
    required this.content,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  final String id;
  final String subSceneId;
  final String sceneScopeId;
  final SubSceneReviewCategory category;
  final String reviewer;
  final String content;
  final int createdAtMs;
  final int updatedAtMs;

  SubSceneReviewEntry copyWith({
    SubSceneReviewCategory? category,
    String? reviewer,
    String? content,
    int? updatedAtMs,
  }) => SubSceneReviewEntry(
    id: id,
    subSceneId: subSceneId,
    sceneScopeId: sceneScopeId,
    category: category ?? this.category,
    reviewer: reviewer ?? this.reviewer,
    content: content ?? this.content,
    createdAtMs: createdAtMs,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'subSceneId': subSceneId,
    'sceneScopeId': sceneScopeId,
    'category': category.name,
    'reviewer': reviewer,
    'content': content,
    'createdAtMs': createdAtMs,
    'updatedAtMs': updatedAtMs,
  };

  factory SubSceneReviewEntry.fromJson(Map<String, Object?> json) =>
      SubSceneReviewEntry(
        id: json['id'] as String,
        subSceneId: json['subSceneId'] as String,
        sceneScopeId: json['sceneScopeId'] as String,
        category: SubSceneReviewCategory.values.byName(
          json['category'] as String,
        ),
        reviewer: json['reviewer'] as String,
        content: json['content'] as String,
        createdAtMs: json['createdAtMs'] as int,
        updatedAtMs: json['updatedAtMs'] as int,
      );
}

/// A scene-level review boundary inside one chapter. It records only an anchor
/// (start/end offsets plus move tolerance), never a copy of the prose.
final class ChapterSubScene {
  const ChapterSubScene({
    required this.id,
    required this.sceneScopeId,
    required this.title,
    required this.anchor,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  final String id;
  final String sceneScopeId;
  final String title;
  final ReviewAnchor anchor;
  final int createdAtMs;
  final int updatedAtMs;

  int? get start => anchor.effectiveStart;
  int? get end => anchor.effectiveEnd;
  bool get isResolved => start != null && end != null;
  String get quotedText => anchor.quotedText;

  ChapterSubScene copyWith({
    String? title,
    ReviewAnchor? anchor,
    int? updatedAtMs,
  }) => ChapterSubScene(
    id: id,
    sceneScopeId: sceneScopeId,
    title: title ?? this.title,
    anchor: anchor ?? this.anchor,
    createdAtMs: createdAtMs,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'sceneScopeId': sceneScopeId,
    'title': title,
    'anchor': anchor.toJson(),
    'createdAtMs': createdAtMs,
    'updatedAtMs': updatedAtMs,
  };

  factory ChapterSubScene.fromJson(Map<String, Object?> json) =>
      ChapterSubScene(
        id: json['id'] as String,
        sceneScopeId: json['sceneScopeId'] as String,
        title: json['title'] as String,
        anchor: ReviewAnchor.fromJson(json['anchor'] as Map<String, Object?>),
        createdAtMs: json['createdAtMs'] as int,
        updatedAtMs: json['updatedAtMs'] as int,
      );
}

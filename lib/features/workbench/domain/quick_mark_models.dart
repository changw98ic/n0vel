import 'review_anchor.dart';

enum QuickMarkCategory {
  typo('错别字'),
  unnaturalExpression('表达不自然'),
  characterOoc('人物性格不符'),
  dialogueRevision('对话需要修改'),
  plotLogic('剧情逻辑问题'),
  pacing('节奏问题'),
  expandDescription('需要补充描写'),
  trimRedundancy('需要删除冗余内容'),
  custom('自定义修改要求');

  const QuickMarkCategory(this.label);

  final String label;
}

enum QuickMarkStatus { open, resolved }

final class QuickMarkAnnotation {
  const QuickMarkAnnotation({
    required this.id,
    required this.sceneScopeId,
    required this.category,
    required this.note,
    required this.status,
    required this.anchor,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  final String id;
  final String sceneScopeId;
  final QuickMarkCategory category;
  final String note;
  final QuickMarkStatus status;
  final ReviewAnchor anchor;
  final int createdAtMs;
  final int updatedAtMs;

  QuickMarkAnnotation copyWith({
    QuickMarkCategory? category,
    String? note,
    QuickMarkStatus? status,
    ReviewAnchor? anchor,
    int? updatedAtMs,
  }) => QuickMarkAnnotation(
    id: id,
    sceneScopeId: sceneScopeId,
    category: category ?? this.category,
    note: note ?? this.note,
    status: status ?? this.status,
    anchor: anchor ?? this.anchor,
    createdAtMs: createdAtMs,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'sceneScopeId': sceneScopeId,
    'category': category.name,
    'note': note,
    'status': status.name,
    'anchor': anchor.toJson(),
    'createdAtMs': createdAtMs,
    'updatedAtMs': updatedAtMs,
  };

  factory QuickMarkAnnotation.fromJson(Map<String, Object?> json) =>
      QuickMarkAnnotation(
        id: json['id'] as String,
        sceneScopeId: json['sceneScopeId'] as String,
        category: QuickMarkCategory.values.byName(json['category'] as String),
        note: json['note'] as String,
        status: QuickMarkStatus.values.byName(json['status'] as String),
        anchor: ReviewAnchor.fromJson(json['anchor'] as Map<String, Object?>),
        createdAtMs: json['createdAtMs'] as int,
        updatedAtMs: json['updatedAtMs'] as int,
      );
}

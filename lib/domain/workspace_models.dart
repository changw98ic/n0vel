// ============================================================================
// Core Domain Models — workspace entities and value types.
// ============================================================================

import 'scene_location_parts.dart';
export 'scene_location_parts.dart';

enum AuditIssueStatus { open, resolved, ignored }

enum ProjectTransferState {
  ready,
  importSuccess,
  exportSuccess,
  overwriteSuccess,
  overwriteConfirm,
  invalidPackage,
  missingManifest,
  noExportableProject,
  majorVersionBlocked,
  minorVersionWarning,
  integrityCheckFailed,
}

// ============================================================================
// Record Classes
// ============================================================================

class ProjectRecord {
  const ProjectRecord({
    required this.id,
    required this.sceneId,
    required this.title,
    required this.genre,
    required this.summary,
    required this.recentLocation,
    required this.lastOpenedAtMs,
  });

  final String id;
  final String sceneId;
  final String title;
  final String genre;
  final String summary;
  final String recentLocation;
  final int lastOpenedAtMs;

  String get tag => projectTagFor(lastOpenedAtMs);
  String get displayRecentLocation {
    final trimmed = recentLocation.trim();
    return trimmed.isEmpty ? '' : trimmed;
  }

  ProjectRecord copyWith({
    String? id,
    String? sceneId,
    String? title,
    String? genre,
    String? summary,
    String? recentLocation,
    int? lastOpenedAtMs,
  }) {
    return ProjectRecord(
      id: id ?? this.id,
      sceneId: sceneId ?? this.sceneId,
      title: title ?? this.title,
      genre: genre ?? this.genre,
      summary: summary ?? this.summary,
      recentLocation: recentLocation ?? this.recentLocation,
      lastOpenedAtMs: lastOpenedAtMs ?? this.lastOpenedAtMs,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'sceneId': sceneId,
      'title': title,
      'genre': genre,
      'summary': summary,
      'recentLocation': recentLocation,
      'lastOpenedAtMs': lastOpenedAtMs,
    };
  }

  static ProjectRecord fromJson(Map<Object?, Object?> json) {
    return ProjectRecord(
      id: json['id']?.toString() ?? generateProjectId(),
      sceneId: json['sceneId']?.toString() ?? generateSceneId(),
      title: fallbackDisplayText(json['title'], fallback: '新建项目'),
      genre: json['genre']?.toString() ?? '',
      summary: json['summary']?.toString() ?? '',
      recentLocation: json['recentLocation']?.toString() ?? '',
      lastOpenedAtMs: parseProjectOpenedAt(json['lastOpenedAtMs']),
    );
  }
}

enum SceneWritingStatus {
  outline,
  aiDraft,
  drafting,
  revising,
  completed;

  String get wireValue => name;

  static SceneWritingStatus fromWireValue(Object? value) => values.firstWhere(
    (status) => status.wireValue == value,
    orElse: () => drafting,
  );
}

class SceneRecord {
  const SceneRecord({
    required this.id,
    this.chapterLabel = '第 1 章 / 场景 01',
    this.title = '等待命名',
    this.summary = '等待补充目标、冲突和收束条件。',
    this.writingStatus = SceneWritingStatus.drafting,
    this.volumeTitle = '',
  });

  final String id;
  final String chapterLabel;
  final String title;
  final String summary;
  final SceneWritingStatus writingStatus;

  /// 章节所属卷名；空字符串表示未分卷。
  final String volumeTitle;

  SceneLocationParts get locationParts =>
      SceneLocationParts.fromLabel(displayChapterLabel);

  String get chapterOnlyLabel {
    final base = locationParts.chapterLabel;
    final volume = volumeTitle.trim();
    return volume.isEmpty ? base : '$volume · $base';
  }

  String get displayChapterLabel {
    final trimmed = chapterLabel.trim();
    return trimmed.isEmpty ? '第 1 章 / 场景 01' : trimmed;
  }

  String get displayLocation {
    final label = displayChapterLabel;
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      return label;
    }
    return '$label · $trimmedTitle';
  }

  SceneRecord copyWith({
    String? id,
    String? chapterLabel,
    String? title,
    String? summary,
    SceneWritingStatus? writingStatus,
    String? volumeTitle,
  }) {
    return SceneRecord(
      id: id ?? this.id,
      chapterLabel: chapterLabel ?? this.chapterLabel,
      title: title ?? this.title,
      summary: summary ?? this.summary,
      writingStatus: writingStatus ?? this.writingStatus,
      volumeTitle: volumeTitle ?? this.volumeTitle,
    );
  }

  Map<String, Object?> toJson() {
    final volume = volumeTitle.trim();
    return {
      'id': id,
      'chapterLabel': chapterLabel,
      'title': title,
      'summary': summary,
      'writingStatus': writingStatus.wireValue,
      if (volume.isNotEmpty) 'volumeTitle': volume,
    };
  }

  static SceneRecord fromJson(Map<Object?, Object?> json) {
    return SceneRecord(
      id: json['id']?.toString() ?? generateSceneId(),
      chapterLabel: json['chapterLabel']?.toString() ?? '第 1 章 / 场景 01',
      title: json['title']?.toString() ?? '等待命名',
      summary: json['summary']?.toString() ?? '等待补充目标、冲突和收束条件。',
      writingStatus: SceneWritingStatus.fromWireValue(json['writingStatus']),
      volumeTitle: json['volumeTitle']?.toString() ?? '',
    );
  }
}

class CharacterRecord {
  const CharacterRecord({
    required this.id,
    this.name = '新角色',
    this.role = '',
    this.note = '',
    this.need = '',
    this.summary = '',
    this.referenceSummary = '',
    this.linkedSceneIds = const [],
  });

  final String id;
  final String name;
  final String role;
  final String note;
  final String need;
  final String summary;
  final String referenceSummary;
  final List<String> linkedSceneIds;

  CharacterRecord copyWith({
    String? id,
    String? name,
    String? role,
    String? note,
    String? need,
    String? summary,
    String? referenceSummary,
    List<String>? linkedSceneIds,
  }) {
    return CharacterRecord(
      id: id ?? this.id,
      name: name ?? this.name,
      role: role ?? this.role,
      note: note ?? this.note,
      need: need ?? this.need,
      summary: summary ?? this.summary,
      referenceSummary: referenceSummary ?? this.referenceSummary,
      linkedSceneIds: linkedSceneIds ?? this.linkedSceneIds,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'name': name,
      'role': role,
      'note': note,
      'need': need,
      'summary': summary,
      'referenceSummary': referenceSummary,
      'linkedSceneIds': linkedSceneIds,
    };
  }

  static CharacterRecord fromJson(Map<Object?, Object?> json) {
    return CharacterRecord(
      id:
          json['id']?.toString() ??
          fallbackScopedRecordId('character', json['name']),
      name: fallbackDisplayText(json['name'], fallback: '新角色'),
      role: json['role']?.toString() ?? '',
      note: json['note']?.toString() ?? '',
      need: json['need']?.toString() ?? '',
      summary: json['summary']?.toString() ?? '',
      referenceSummary: json['referenceSummary']?.toString() ?? '',
      linkedSceneIds: stringListFromRaw(json['linkedSceneIds']),
    );
  }
}

class WorldNodeRecord {
  const WorldNodeRecord({
    required this.id,
    this.title = '新节点',
    this.location = '',
    this.type = '',
    this.detail = '',
    this.summary = '',
    this.ruleSummary = '',
    this.referenceSummary = '',
    this.linkedSceneIds = const [],
  });

  final String id;
  final String title;
  final String location;
  final String type;
  final String detail;
  final String summary;
  final String ruleSummary;
  final String referenceSummary;
  final List<String> linkedSceneIds;

  WorldNodeRecord copyWith({
    String? id,
    String? title,
    String? location,
    String? type,
    String? detail,
    String? summary,
    String? ruleSummary,
    String? referenceSummary,
    List<String>? linkedSceneIds,
  }) {
    return WorldNodeRecord(
      id: id ?? this.id,
      title: title ?? this.title,
      location: location ?? this.location,
      type: type ?? this.type,
      detail: detail ?? this.detail,
      summary: summary ?? this.summary,
      ruleSummary: ruleSummary ?? this.ruleSummary,
      referenceSummary: referenceSummary ?? this.referenceSummary,
      linkedSceneIds: linkedSceneIds ?? this.linkedSceneIds,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'title': title,
      'location': location,
      'type': type,
      'detail': detail,
      'summary': summary,
      'ruleSummary': ruleSummary,
      'referenceSummary': referenceSummary,
      'linkedSceneIds': linkedSceneIds,
    };
  }

  static WorldNodeRecord fromJson(Map<Object?, Object?> json) {
    return WorldNodeRecord(
      id:
          json['id']?.toString() ??
          fallbackScopedRecordId('world', json['title']),
      title: fallbackDisplayText(json['title'], fallback: '新节点'),
      location: json['location']?.toString() ?? '',
      type: json['type']?.toString() ?? '',
      detail: json['detail']?.toString() ?? '',
      summary: json['summary']?.toString() ?? '',
      ruleSummary: json['ruleSummary']?.toString() ?? '',
      referenceSummary: json['referenceSummary']?.toString() ?? '',
      linkedSceneIds: stringListFromRaw(json['linkedSceneIds']),
    );
  }
}

class AuditIssueRecord {
  const AuditIssueRecord({
    required this.id,
    this.title = '待处理问题',
    this.evidence = '',
    this.target = '',
    this.status = AuditIssueStatus.open,
    this.ignoreReason = '',
    this.lastAction = '等待处理',
  });

  final String id;
  final String title;
  final String evidence;
  final String target;
  final AuditIssueStatus status;
  final String ignoreReason;
  final String lastAction;

  bool get isOpen => status == AuditIssueStatus.open;

  AuditIssueRecord copyWith({
    String? id,
    String? title,
    String? evidence,
    String? target,
    AuditIssueStatus? status,
    String? ignoreReason,
    String? lastAction,
  }) {
    return AuditIssueRecord(
      id: id ?? this.id,
      title: title ?? this.title,
      evidence: evidence ?? this.evidence,
      target: target ?? this.target,
      status: status ?? this.status,
      ignoreReason: ignoreReason ?? this.ignoreReason,
      lastAction: lastAction ?? this.lastAction,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'title': title,
      'evidence': evidence,
      'target': target,
      'status': status.name,
      'ignoreReason': ignoreReason,
      'lastAction': lastAction,
    };
  }

  static AuditIssueRecord fromJson(Map<Object?, Object?> json) {
    return AuditIssueRecord(
      id:
          json['id']?.toString() ??
          fallbackScopedRecordId('audit', json['title']),
      title: fallbackDisplayText(json['title'], fallback: '待处理问题'),
      evidence: json['evidence']?.toString() ?? '',
      target: json['target']?.toString() ?? '',
      status: decodeAuditIssueStatus(json['status']),
      ignoreReason: json['ignoreReason']?.toString() ?? '',
      lastAction: json['lastAction']?.toString() ?? '等待处理',
    );
  }
}

class StyleProfileRecord {
  const StyleProfileRecord({
    required this.id,
    this.name = '默认风格',
    this.source = 'questionnaire',
    this.jsonData = const {},
  });

  final String id;
  final String name;
  final String source;
  final Map<String, Object?> jsonData;

  StyleProfileRecord copyWith({
    String? id,
    String? name,
    String? source,
    Map<String, Object?>? jsonData,
  }) {
    return StyleProfileRecord(
      id: id ?? this.id,
      name: name ?? this.name,
      source: source ?? this.source,
      jsonData: jsonData ?? this.jsonData,
    );
  }

  Map<String, Object?> toJson() {
    return {'id': id, 'name': name, 'source': source, 'jsonData': jsonData};
  }

  static StyleProfileRecord fromJson(Map<Object?, Object?> json) {
    return StyleProfileRecord(
      id:
          json['id']?.toString() ??
          fallbackScopedRecordId('style', json['name']),
      name: fallbackDisplayText(json['name'], fallback: '默认风格'),
      source: json['source']?.toString() ?? 'questionnaire',
      jsonData: stringObjectMapFromRaw(json['jsonData']),
    );
  }
}

/// 角色关系记录
///
/// 表示 from_character_id → to_character_id 的单向关系。
/// 反向关系需显式创建另一条记录。
class CharacterRelationRecord {
  const CharacterRelationRecord({
    required this.id,
    required this.projectId,
    required this.fromCharacterId,
    required this.toCharacterId,
    required this.relationType,
    this.note = '',
    this.createdAtMs = 0,
  });

  final String id;
  final String projectId;
  final String fromCharacterId;
  final String toCharacterId;
  final String relationType;
  final String note;
  final int createdAtMs;

  /// 是否是自反关系（自己指向自己）
  bool get isSelfRelation => fromCharacterId == toCharacterId;

  CharacterRelationRecord copyWith({
    String? id,
    String? projectId,
    String? fromCharacterId,
    String? toCharacterId,
    String? relationType,
    String? note,
    int? createdAtMs,
  }) {
    return CharacterRelationRecord(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      fromCharacterId: fromCharacterId ?? this.fromCharacterId,
      toCharacterId: toCharacterId ?? this.toCharacterId,
      relationType: relationType ?? this.relationType,
      note: note ?? this.note,
      createdAtMs: createdAtMs ?? this.createdAtMs,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'projectId': projectId,
      'fromCharacterId': fromCharacterId,
      'toCharacterId': toCharacterId,
      'relationType': relationType,
      'note': note,
      'createdAtMs': createdAtMs,
    };
  }

  static CharacterRelationRecord fromJson(Map<String, Object?> json) {
    return CharacterRelationRecord(
      id: json['id']?.toString() ?? '',
      projectId: json['projectId']?.toString() ?? '',
      fromCharacterId: json['fromCharacterId']?.toString() ?? '',
      toCharacterId: json['toCharacterId']?.toString() ?? '',
      relationType: json['relationType']?.toString() ?? '',
      note: json['note']?.toString() ?? '',
      createdAtMs: int.tryParse(json['createdAtMs']?.toString() ?? '') ?? 0,
    );
  }
}

/// 生成角色关系 ID
String generateCharacterRelationId() {
  return 'rel-${DateTime.now().microsecondsSinceEpoch}';
}

// ============================================================================
// Helper Functions
// ============================================================================

String generateProjectId() {
  return 'project-${DateTime.now().microsecondsSinceEpoch}';
}

String generateSceneId() {
  return 'scene-${DateTime.now().microsecondsSinceEpoch}';
}

String projectTagFor(int lastOpenedAtMs) {
  final delta = DateTime.now().difference(
    DateTime.fromMillisecondsSinceEpoch(lastOpenedAtMs),
  );
  if (delta.inHours < 6) {
    return '刚刚打开';
  }
  if (delta.inDays < 1) {
    return '今天打开';
  }
  if (delta.inDays == 1) {
    return '昨天打开';
  }
  return '${delta.inDays} 天前打开';
}

int parseProjectOpenedAt(Object? raw) {
  return int.tryParse(raw?.toString() ?? '') ??
      DateTime.now().millisecondsSinceEpoch;
}

String fallbackScopedRecordId(String prefix, Object? seed) {
  final normalized = seed?.toString().trim().toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]+'),
    '-',
  );
  if (normalized == null || normalized.isEmpty) {
    return '$prefix-fallback';
  }
  return '$prefix-$normalized';
}

String fallbackDisplayText(Object? raw, {required String fallback}) {
  final trimmed = raw?.toString().trim() ?? '';
  return trimmed.isEmpty ? fallback : trimmed;
}

List<String> stringListFromRaw(Object? raw) {
  if (raw is! List) {
    return const <String>[];
  }
  return [
    for (final item in raw)
      if (item.toString().trim().isNotEmpty) item.toString(),
  ];
}

Map<String, Object?> stringObjectMapFromRaw(Object? raw) {
  if (raw is! Map) {
    return const <String, Object?>{};
  }
  return {for (final entry in raw.entries) entry.key.toString(): entry.value};
}

AuditIssueStatus decodeAuditIssueStatus(Object? raw) {
  return switch (raw?.toString()) {
    'resolved' => AuditIssueStatus.resolved,
    'ignored' => AuditIssueStatus.ignored,
    _ => AuditIssueStatus.open,
  };
}

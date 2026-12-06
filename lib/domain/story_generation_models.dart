const String fallbackStoryGenerationProjectId = 'project-yuechao';

enum ChapterBatchItemStatus { queued, running, completed, failed, cancelled }

class ChapterBatchItemState {
  ChapterBatchItemState({
    required this.chapterLabel,
    required List<String> sceneIds,
    this.status = ChapterBatchItemStatus.queued,
    this.runId,
    this.error,
    this.startedAtMs,
    this.finishedAtMs,
  }) : sceneIds = List.unmodifiable(sceneIds);

  final String chapterLabel;
  final List<String> sceneIds;
  final ChapterBatchItemStatus status;
  final String? runId;
  final String? error;
  final int? startedAtMs;
  final int? finishedAtMs;

  bool get canResume =>
      status == ChapterBatchItemStatus.failed ||
      status == ChapterBatchItemStatus.queued;

  ChapterBatchItemState transition(
    ChapterBatchItemStatus next, {
    String? runId,
    String? error,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final running = next == ChapterBatchItemStatus.running;
    return ChapterBatchItemState(
      chapterLabel: chapterLabel,
      sceneIds: sceneIds,
      status: next,
      runId: runId ?? this.runId,
      error: error,
      startedAtMs: running && status != next ? now : startedAtMs,
      finishedAtMs: running ? null : now,
    );
  }

  Map<String, Object?> toJson() => {
    'chapterLabel': chapterLabel,
    'sceneIds': sceneIds,
    'status': status.name,
    'runId': runId,
    'error': error,
    'startedAtMs': startedAtMs,
    'finishedAtMs': finishedAtMs,
  };

  factory ChapterBatchItemState.fromJson(Map<String, Object?> json) {
    return ChapterBatchItemState(
      chapterLabel: json['chapterLabel'] as String,
      sceneIds: (json['sceneIds'] as List).cast<String>(),
      status: ChapterBatchItemStatus.values.byName(json['status'] as String),
      runId: json['runId'] as String?,
      error: json['error'] as String?,
      startedAtMs: json['startedAtMs'] as int?,
      finishedAtMs: json['finishedAtMs'] as int?,
    );
  }
}

class ChapterBatchGenerationJob {
  ChapterBatchGenerationJob({
    required this.projectId,
    required this.createdAtMs,
    required List<ChapterBatchItemState> items,
  }) : items = List.unmodifiable(items);

  final String projectId;
  final int createdAtMs;
  final List<ChapterBatchItemState> items;

  bool get canResume => items.any((item) => item.canResume);

  ChapterBatchGenerationJob withItems(List<ChapterBatchItemState> items) =>
      ChapterBatchGenerationJob(
        projectId: projectId,
        createdAtMs: createdAtMs,
        items: items,
      );

  Map<String, Object?> toJson() => {
    'projectId': projectId,
    'createdAtMs': createdAtMs,
    'items': [for (final item in items) item.toJson()],
  };

  factory ChapterBatchGenerationJob.fromJson(Map<String, Object?> json) {
    return ChapterBatchGenerationJob(
      projectId: json['projectId'] as String,
      createdAtMs: json['createdAtMs'] as int,
      items: [
        for (final item in json['items'] as List)
          ChapterBatchItemState.fromJson(
            Map<String, Object?>.from(item as Map),
          ),
      ],
    );
  }
}

enum StorySceneGenerationStatus {
  pending,
  directing,
  roleRunning,
  drafting,
  reviewing,
  passed,
  invalidated,
  blocked,
}

enum StoryChapterGenerationStatus {
  pending,
  inProgress,
  reviewing,
  passed,
  invalidated,
  blocked,
}

enum StoryReviewStatus { pending, passed, failed, softFailed, hardFailed }

class StorySceneGenerationState {
  StorySceneGenerationState({
    required this.sceneId,
    required this.status,
    required this.judgeStatus,
    required this.consistencyStatus,
    required this.proseRetryCount,
    required this.directorRetryCount,
    List<String> castRoleIds = const [],
    List<String> worldNodeIds = const [],
    required this.upstreamFingerprint,
    this.memoryFingerprint = '',
    List<String> invalidationEdges = const [],
    this.terminalReason = '',
  }) : castRoleIds = List.unmodifiable([...castRoleIds]),
       worldNodeIds = List.unmodifiable([...worldNodeIds]),
       invalidationEdges = List.unmodifiable([...invalidationEdges]);

  final String sceneId;
  final StorySceneGenerationStatus status;
  final StoryReviewStatus judgeStatus;
  final StoryReviewStatus consistencyStatus;
  final int proseRetryCount;
  final int directorRetryCount;
  final List<String> castRoleIds;
  final List<String> worldNodeIds;
  final String upstreamFingerprint;

  final String memoryFingerprint;

  final List<String> invalidationEdges;

  /// Machine-readable terminal outcome detail for blocked terminal scenes.
  ///
  /// Empty means an ordinary failure/blocker. Known values include
  /// `cancelled`, which keeps user cancellation distinct from generation
  /// failure in downstream event streams.
  final String terminalReason;

  StorySceneGenerationState copyWith({
    String? sceneId,
    StorySceneGenerationStatus? status,
    StoryReviewStatus? judgeStatus,
    StoryReviewStatus? consistencyStatus,
    int? proseRetryCount,
    int? directorRetryCount,
    List<String>? castRoleIds,
    List<String>? worldNodeIds,
    String? upstreamFingerprint,
    String? memoryFingerprint,
    List<String>? invalidationEdges,
    String? terminalReason,
  }) {
    return StorySceneGenerationState(
      sceneId: sceneId ?? this.sceneId,
      status: status ?? this.status,
      judgeStatus: judgeStatus ?? this.judgeStatus,
      consistencyStatus: consistencyStatus ?? this.consistencyStatus,
      proseRetryCount: proseRetryCount ?? this.proseRetryCount,
      directorRetryCount: directorRetryCount ?? this.directorRetryCount,
      castRoleIds: [...(castRoleIds ?? this.castRoleIds)],
      worldNodeIds: [...(worldNodeIds ?? this.worldNodeIds)],
      upstreamFingerprint: upstreamFingerprint ?? this.upstreamFingerprint,
      memoryFingerprint: memoryFingerprint ?? this.memoryFingerprint,
      invalidationEdges: [...(invalidationEdges ?? this.invalidationEdges)],
      terminalReason: terminalReason ?? this.terminalReason,
    );
  }

  StorySceneGenerationState deepCopy() => StorySceneGenerationState(
    sceneId: sceneId,
    status: status,
    judgeStatus: judgeStatus,
    consistencyStatus: consistencyStatus,
    proseRetryCount: proseRetryCount,
    directorRetryCount: directorRetryCount,
    castRoleIds: castRoleIds,
    worldNodeIds: worldNodeIds,
    upstreamFingerprint: upstreamFingerprint,
    memoryFingerprint: memoryFingerprint,
    invalidationEdges: invalidationEdges,
    terminalReason: terminalReason,
  );

  Map<String, Object?> toJson() {
    return {
      'sceneId': sceneId,
      'status': status.name,
      'judgeStatus': judgeStatus.name,
      'consistencyStatus': consistencyStatus.name,
      'proseRetryCount': proseRetryCount,
      'directorRetryCount': directorRetryCount,
      'castRoleIds': [for (final roleId in castRoleIds) roleId],
      'worldNodeIds': [for (final worldNodeId in worldNodeIds) worldNodeId],
      'upstreamFingerprint': upstreamFingerprint,
      'memoryFingerprint': memoryFingerprint,
      'invalidationEdges': [for (final edge in invalidationEdges) edge],
      if (terminalReason.isNotEmpty) 'terminalReason': terminalReason,
    };
  }

  static StorySceneGenerationState fromJson(Map<String, Object?> json) {
    return StorySceneGenerationState(
      sceneId: json['sceneId']?.toString() ?? json['id']?.toString() ?? '',
      status: storySceneGenerationStatusFromRaw(json['status']),
      judgeStatus: storyReviewStatusFromRaw(json['judgeStatus']),
      consistencyStatus: storyReviewStatusFromRaw(json['consistencyStatus']),
      proseRetryCount: intFromRaw(json['proseRetryCount']),
      directorRetryCount: intFromRaw(json['directorRetryCount']),
      castRoleIds: stringListFromRaw(json['castRoleIds']),
      worldNodeIds: stringListFromRaw(json['worldNodeIds']),
      upstreamFingerprint: json['upstreamFingerprint']?.toString() ?? '',
      memoryFingerprint: json['memoryFingerprint']?.toString() ?? '',
      invalidationEdges: stringListFromRaw(json['invalidationEdges']),
      terminalReason: json['terminalReason']?.toString() ?? '',
    );
  }
}

class StoryChapterGenerationState {
  StoryChapterGenerationState({
    required this.chapterId,
    required this.status,
    this.targetLength = 0,
    this.actualLength = 0,
    List<String> participatingRoleIds = const [],
    List<String> worldNodeIds = const [],
    List<StorySceneGenerationState> scenes = const [],
  }) : participatingRoleIds = List.unmodifiable([...participatingRoleIds]),
       worldNodeIds = List.unmodifiable([...worldNodeIds]),
       scenes = List.unmodifiable([...scenes]);

  final String chapterId;
  final StoryChapterGenerationStatus status;
  final int targetLength;
  final int actualLength;
  final List<String> participatingRoleIds;
  final List<String> worldNodeIds;
  final List<StorySceneGenerationState> scenes;

  StoryChapterGenerationState copyWith({
    String? chapterId,
    StoryChapterGenerationStatus? status,
    int? targetLength,
    int? actualLength,
    List<String>? participatingRoleIds,
    List<String>? worldNodeIds,
    List<StorySceneGenerationState>? scenes,
  }) {
    return StoryChapterGenerationState(
      chapterId: chapterId ?? this.chapterId,
      status: status ?? this.status,
      targetLength: targetLength ?? this.targetLength,
      actualLength: actualLength ?? this.actualLength,
      participatingRoleIds: [
        ...(participatingRoleIds ?? this.participatingRoleIds),
      ],
      worldNodeIds: [...(worldNodeIds ?? this.worldNodeIds)],
      scenes: [...(scenes ?? this.scenes)],
    );
  }

  StoryChapterGenerationState deepCopy() => StoryChapterGenerationState(
    chapterId: chapterId,
    status: status,
    targetLength: targetLength,
    actualLength: actualLength,
    participatingRoleIds: participatingRoleIds,
    worldNodeIds: worldNodeIds,
    scenes: [for (final scene in scenes) scene.deepCopy()],
  );

  Map<String, Object?> toJson() {
    return {
      'chapterId': chapterId,
      'status': status.name,
      'targetLength': targetLength,
      'actualLength': actualLength,
      'participatingRoleIds': [
        for (final roleId in participatingRoleIds) roleId,
      ],
      'worldNodeIds': [for (final worldNodeId in worldNodeIds) worldNodeId],
      'scenes': [for (final scene in scenes) scene.toJson()],
    };
  }

  static StoryChapterGenerationState fromJson(Map<String, Object?> json) {
    final rawScenes = json['scenes'] as List<Object?>? ?? const [];
    return StoryChapterGenerationState(
      chapterId: json['chapterId']?.toString() ?? json['id']?.toString() ?? '',
      status: storyChapterGenerationStatusFromRaw(json['status']),
      targetLength: intFromRaw(json['targetLength']),
      actualLength: intFromRaw(json['actualLength']),
      participatingRoleIds: stringListFromRaw(json['participatingRoleIds']),
      worldNodeIds: stringListFromRaw(json['worldNodeIds']),
      scenes: [
        for (final scene in rawScenes)
          if (scene is Map)
            StorySceneGenerationState.fromJson(asStringObjectMap(scene)),
      ],
    );
  }
}

class StoryGenerationSnapshot {
  StoryGenerationSnapshot({
    required this.projectId,
    List<StoryChapterGenerationState> chapters = const [],
    Set<String> downstreamReviewSceneIds = const {},
  }) : chapters = List.unmodifiable([...chapters]),
       downstreamReviewSceneIds = Set.unmodifiable(downstreamReviewSceneIds);

  final String projectId;
  final List<StoryChapterGenerationState> chapters;
  final Set<String> downstreamReviewSceneIds;

  StoryGenerationSnapshot copyWith({
    String? projectId,
    List<StoryChapterGenerationState>? chapters,
    Set<String>? downstreamReviewSceneIds,
  }) {
    return StoryGenerationSnapshot(
      projectId: projectId ?? this.projectId,
      chapters: [...(chapters ?? this.chapters)],
      downstreamReviewSceneIds:
          downstreamReviewSceneIds ?? this.downstreamReviewSceneIds,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'projectId': projectId,
      'chapters': [for (final chapter in chapters) chapter.toJson()],
      if (downstreamReviewSceneIds.isNotEmpty)
        'downstreamReviewSceneIds': downstreamReviewSceneIds.toList(),
    };
  }

  StoryGenerationSnapshot deepCopy() => StoryGenerationSnapshot(
    projectId: projectId,
    chapters: [for (final chapter in chapters) chapter.deepCopy()],
    downstreamReviewSceneIds: downstreamReviewSceneIds,
  );

  static StoryGenerationSnapshot empty(String projectId) {
    return StoryGenerationSnapshot(projectId: projectId);
  }

  static StoryGenerationSnapshot fromJson(Map<String, Object?> json) {
    final rawChapters = json['chapters'] as List<Object?>? ?? const [];
    return StoryGenerationSnapshot(
      projectId:
          json['projectId']?.toString() ?? fallbackStoryGenerationProjectId,
      chapters: [
        for (final chapter in rawChapters)
          if (chapter is Map)
            StoryChapterGenerationState.fromJson(asStringObjectMap(chapter)),
      ],
      downstreamReviewSceneIds: stringListFromRaw(
        json['downstreamReviewSceneIds'],
      ).toSet(),
    );
  }
}

Map<String, Object?> asStringObjectMap(Object? value) {
  if (value is! Map) {
    return const {};
  }
  return {for (final entry in value.entries) entry.key.toString(): entry.value};
}

List<String> stringListFromRaw(Object? value) {
  if (value is! List) {
    return const [];
  }
  return [
    for (final item in value)
      if (item != null && item.toString().trim().isNotEmpty) item.toString(),
  ];
}

int intFromRaw(Object? value) {
  if (value is int) {
    return value;
  }
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

final _sceneStatusByName = {
  for (final v in StorySceneGenerationStatus.values) v.name: v,
};

StorySceneGenerationStatus storySceneGenerationStatusFromRaw(Object? value) =>
    _sceneStatusByName[value?.toString()] ?? StorySceneGenerationStatus.pending;

final _chapterStatusByName = {
  for (final v in StoryChapterGenerationStatus.values) v.name: v,
  'in_progress': StoryChapterGenerationStatus.inProgress,
};

StoryChapterGenerationStatus storyChapterGenerationStatusFromRaw(
  Object? value,
) =>
    _chapterStatusByName[value?.toString()] ??
    StoryChapterGenerationStatus.pending;

final _reviewStatusByName = {
  for (final v in StoryReviewStatus.values) v.name: v,
};

StoryReviewStatus storyReviewStatusFromRaw(Object? value) =>
    _reviewStatusByName[value?.toString()] ?? StoryReviewStatus.pending;

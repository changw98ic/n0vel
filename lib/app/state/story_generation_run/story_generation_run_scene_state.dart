part of '../story_generation_run_store.dart';

extension _StoryGenerationRunSceneState on StoryGenerationRunStore {
  Future<void> _recordSceneState({
    required String projectId,
    required SceneBrief brief,
    required StorySceneGenerationStatus status,
    required StoryReviewStatus reviewStatus,
    String terminalReason = '',
    List<SceneRecord>? projectScenes,
  }) {
    return _generationStore.updateSnapshotForProject(projectId, (snapshot) {
      final chapters = List<StoryChapterGenerationState>.from(
        snapshot.chapters,
      );
      final chapterIndex = chapters.indexWhere(
        (chapter) => chapter.chapterId == brief.chapterId,
      );
      final existingChapter = chapterIndex == -1
          ? StoryChapterGenerationState(
              chapterId: brief.chapterId,
              status: StoryChapterGenerationStatus.pending,
              targetLength: brief.targetLength,
              participatingRoleIds: _castRoleIdsForBrief(brief),
              worldNodeIds: brief.worldNodeIds,
            )
          : chapters[chapterIndex];

      final scenes = List<StorySceneGenerationState>.from(
        existingChapter.scenes,
      );
      final sceneIndex = scenes.indexWhere(
        (scene) => scene.sceneId == brief.sceneId,
      );
      final nextScene = sceneIndex == -1
          ? StorySceneGenerationState(
              sceneId: brief.sceneId,
              status: status,
              judgeStatus: reviewStatus,
              consistencyStatus: reviewStatus,
              proseRetryCount: 0,
              directorRetryCount: 0,
              castRoleIds: _castRoleIdsForBrief(brief),
              worldNodeIds: brief.worldNodeIds,
              upstreamFingerprint: '',
              terminalReason: terminalReason,
            )
          : scenes[sceneIndex].copyWith(
              status: status,
              judgeStatus: reviewStatus,
              consistencyStatus: reviewStatus,
              castRoleIds: scenes[sceneIndex].castRoleIds.isEmpty
                  ? _castRoleIdsForBrief(brief)
                  : null,
              worldNodeIds: scenes[sceneIndex].worldNodeIds.isEmpty
                  ? brief.worldNodeIds
                  : null,
              terminalReason: terminalReason,
            );
      if (sceneIndex == -1) {
        scenes.add(nextScene);
      } else {
        scenes[sceneIndex] = nextScene;
      }

      final nextChapter = existingChapter.copyWith(
        targetLength: existingChapter.targetLength == 0
            ? brief.targetLength
            : existingChapter.targetLength,
        participatingRoleIds: existingChapter.participatingRoleIds.isEmpty
            ? _castRoleIdsForBrief(brief)
            : null,
        worldNodeIds: existingChapter.worldNodeIds.isEmpty
            ? brief.worldNodeIds
            : null,
        scenes: scenes,
      );
      if (chapterIndex == -1) {
        chapters.add(nextChapter);
      } else {
        chapters[chapterIndex] = nextChapter;
      }

      final chapterLabel = chapterLabelOnly(brief.chapterId);
      final matching = [
        for (var index = 0; index < chapters.length; index++)
          if (chapterLabelOnly(chapters[index].chapterId) == chapterLabel)
            index,
      ];
      final statuses = {
        for (final index in matching)
          for (final scene in chapters[index].scenes)
            scene.sceneId: scene.status,
      };
      final workspaceScenes =
          projectScenes ??
          (projectId == _workspaceStore.currentProjectId
              ? _workspaceStore.scenes
              : const <SceneRecord>[]);
      for (final scene in workspaceScenes) {
        if (scene.chapterOnlyLabel != chapterLabel) continue;
        statuses.putIfAbsent(
          scene.id,
          () => scene.writingStatus == SceneWritingStatus.completed
              ? StorySceneGenerationStatus.passed
              : StorySceneGenerationStatus.pending,
        );
      }
      final chapterStatus = _aggregateChapterStatus(statuses.values);
      for (final index in matching) {
        chapters[index] = chapters[index].copyWith(status: chapterStatus);
      }
      return snapshot.copyWith(chapters: chapters);
    });
  }

  Future<void> _recordCancelledScene(String projectId, SceneRecord scene) {
    return _recordSceneState(
      projectId: projectId,
      brief: SceneBrief(
        projectId: projectId,
        chapterId: scene.chapterLabel,
        chapterTitle: scene.chapterLabel,
        sceneId: scene.id,
        sceneTitle: scene.title,
        sceneSummary: scene.summary,
      ),
      status: StorySceneGenerationStatus.blocked,
      reviewStatus: StoryReviewStatus.failed,
      terminalReason: 'cancelled',
    );
  }

  StoryChapterGenerationStatus _chapterStatusForSceneStatus(
    StorySceneGenerationStatus status,
  ) {
    return switch (status) {
      StorySceneGenerationStatus.passed => StoryChapterGenerationStatus.passed,
      StorySceneGenerationStatus.blocked =>
        StoryChapterGenerationStatus.blocked,
      StorySceneGenerationStatus.invalidated =>
        StoryChapterGenerationStatus.invalidated,
      StorySceneGenerationStatus.reviewing =>
        StoryChapterGenerationStatus.reviewing,
      StorySceneGenerationStatus.pending =>
        StoryChapterGenerationStatus.pending,
      StorySceneGenerationStatus.directing ||
      StorySceneGenerationStatus.roleRunning ||
      StorySceneGenerationStatus.drafting =>
        StoryChapterGenerationStatus.inProgress,
    };
  }

  StoryChapterGenerationStatus _aggregateChapterStatus(
    Iterable<StorySceneGenerationStatus> statuses,
  ) {
    final chapterStatuses = statuses.map(_chapterStatusForSceneStatus).toSet();
    return const [
      StoryChapterGenerationStatus.inProgress,
      StoryChapterGenerationStatus.reviewing,
      StoryChapterGenerationStatus.blocked,
      StoryChapterGenerationStatus.invalidated,
      StoryChapterGenerationStatus.pending,
      StoryChapterGenerationStatus.passed,
    ].firstWhere(chapterStatuses.contains);
  }

  List<String> _castRoleIdsForBrief(SceneBrief brief) {
    return [for (final cast in brief.cast) cast.characterId];
  }
}

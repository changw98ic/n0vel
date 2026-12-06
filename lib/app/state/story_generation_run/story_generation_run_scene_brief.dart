part of '../story_generation_run_store.dart';

extension _StoryGenerationRunSceneBrief on StoryGenerationRunStore {
  List<AuthorFeedbackItem> _activeRevisionRequestsForCurrentScene({
    required String chapterId,
    required String sceneId,
  }) {
    return _authorFeedbackStore?.activeRevisionRequestsForScene(
          chapterId: chapterId,
          sceneId: sceneId,
        ) ??
        const <AuthorFeedbackItem>[];
  }

  Map<String, Object?> _runtimeMetadata({
    List<AuthorFeedbackItem> revisionRequests = const [],
    String? rulesOverride,
    List<Map<String, Object?>> continuityLedger = const [],
    List<String> revisedPriorSceneIds = const [],
    List<String> priorSceneContext = const [],
  }) {
    final localOnly =
        allowLocalOnlyFallback && !_settingsStore.hasReadyConfiguration;
    final revisionNotes = [
      for (final request in revisionRequests)
        if (request.note.trim().isNotEmpty) request.note.trim(),
      if (rulesOverride != null && rulesOverride.trim().isNotEmpty)
        rulesOverride.trim(),
    ];
    return {
      'structuredRoleplayPipeline': true,
      'roleplayRounds': 1,
      'reviewMode': 'blocking',
      if (revisionNotes.isNotEmpty)
        'authorRevisionRequests': List<String>.unmodifiable(revisionNotes),
      // An empty ledger is valid evidence for the first scene. Omitting the
      // key would make formal execution indistinguishable from a producer
      // that forgot to load continuity state, so every production run carries
      // the explicit (possibly empty) prefix it actually observed.
      'continuityLedger': <Object?>[
        for (final entry in continuityLedger)
          Map<String, Object?>.unmodifiable(entry),
      ],
      'revisedPriorSceneIds': revisedPriorSceneIds,
      'priorSceneContext': priorSceneContext,
      if (localOnly) 'localDirectorOnly': true,
      if (localOnly) 'localStructuredRoleplayOnly': true,
      if (localOnly) 'localEditorialOnly': true,
      if (localOnly) 'localReviewOnly': true,
      if (formalEvaluation) ...FormalEvaluationPolicy.runtimeMetadata(),
    };
  }

  Future<
    ({
      String baseDraft,
      List<String> savedProse,
      List<String> revisedPriorSceneIds,
      List<String> priorSceneContext,
      List<Map<String, Object?>> ledger,
    })
  >
  _readSceneContinuity(_SceneRun run) async {
    final priorScenes = _workspaceStore.scenes
        .takeWhile((scene) => scene.id != run.scene.id)
        .toList();
    final drafts = _draftStore ?? _generationCommitCoordinator?.draftStore;
    final savedProse = <String, String>{};
    if (drafts != null) {
      for (final scene in [...priorScenes, run.scene]) {
        final scope = '${run.projectId}::${scene.id}';
        await drafts.flushForScope(scope);
        savedProse[scene.id] = await drafts.readTextForScope(scope);
      }
    }

    final ledger = _generationLedger;
    final committed =
        ledger?.loadCommittedContinuityLedger(
          projectId: run.projectId,
          sourceSceneIds: [for (final scene in priorScenes) scene.id],
        ) ??
        const <Map<String, Object?>>[];
    final committedHashes = <String, String>{};
    if (ledger != null && drafts != null && priorScenes.isNotEmpty) {
      for (final row in ledger.db.select(
        '''
        SELECT scene_id, final_prose_hash
        FROM story_generation_committed_continuity
        WHERE project_id = ?
        ORDER BY commit_ordinal
        ''',
        [run.projectId],
      )) {
        committedHashes[row['scene_id'] as String] =
            row['final_prose_hash'] as String;
      }
    }
    final revised = [
      for (final scene in priorScenes)
        if (committedHashes[scene.id] case final committedHash?)
          if (GenerationCommitDigest.text(savedProse[scene.id]!) !=
              committedHash)
            scene,
    ];
    final revisedIds = {for (final scene in revised) scene.id};
    final previous = priorScenes.reversed
        .where((scene) => savedProse[scene.id]?.trim().isNotEmpty == true)
        .firstOrNull;
    final context = [
      for (final scene in priorScenes)
        if (savedProse[scene.id] case final prose?)
          if (revisedIds.contains(scene.id))
            '[作者改稿｜${scene.displayLocation}] 已采纳的连续性记录已过期。'
                '本场前情以最新保存的正文为准。\n'
                '${prose.trim().isEmpty ? '作者已清空正文。' : prose.trim()}'
          else if (scene == previous && prose.trim().isNotEmpty)
            '[上一场已保存正文｜${scene.displayLocation}]\n${prose.trim()}',
    ];
    return (
      baseDraft: drafts == null ? '' : savedProse[run.scene.id]!,
      savedProse: savedProse.values.toList(),
      revisedPriorSceneIds: revisedIds.toList(),
      priorSceneContext: context,
      ledger: [
        for (final entry in committed)
          if (!revisedIds.contains(
            entry['sourceSceneId']?.toString().split('/').last,
          ))
            entry,
      ],
    );
  }

  ProjectMaterialSnapshot _materialsWithContinuityLedger(
    ProjectMaterialSnapshot base,
    List<Map<String, Object?>> ledger,
    List<String> priorSceneContext,
  ) {
    if (ledger.isEmpty && priorSceneContext.isEmpty) return base;
    final stateEntries = [...priorSceneContext];
    for (final rawEntry in ledger) {
      final entityId = rawEntry['entityId']?.toString().trim() ?? '';
      final holder = rawEntry['holder']?.toString().trim() ?? '';
      final location = rawEntry['location']?.toString().trim() ?? '';
      final status = rawEntry['status']?.toString().trim() ?? '';
      final source = rawEntry['sourceSceneId']?.toString().trim() ?? '';
      final aliases = rawEntry['aliases'] is List
          ? (rawEntry['aliases'] as List)
                .map((value) => value.toString().trim())
                .where((value) => value.isNotEmpty)
                .join('/')
          : '';
      if (entityId.isEmpty) continue;
      stateEntries.add(
        '[连续性状态] $entityId（$aliases）持有人：$holder；地点：$location；'
        '状态：$status；来源：$source',
      );
    }
    if (stateEntries.isEmpty) return base;
    return ProjectMaterialSnapshot(
      worldFacts: base.worldFacts,
      characterProfiles: base.characterProfiles,
      relationshipHints: base.relationshipHints,
      outlineBeats: base.outlineBeats,
      sceneSummaries: base.sceneSummaries,
      acceptedStates: <String>[...base.acceptedStates, ...stateEntries],
      reviewFindings: base.reviewFindings,
    );
  }

  String _sceneLabel([SceneRecord? target]) {
    return '${_workspaceStore.currentProject.title} / ${(target ?? _workspaceStore.currentScene).displayLocation}';
  }
}

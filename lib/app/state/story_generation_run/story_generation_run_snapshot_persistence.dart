part of '../story_generation_run_store.dart';

extension _StoryGenerationRunSnapshotPersistence on StoryGenerationRunStore {
  Future<void> _restoreCurrentScope() async {
    final projectId = _workspaceStore.currentProjectId;
    await Future.wait([
      _restoreCurrentScene(),
      if (projectId.isNotEmpty) _restoreBatch(projectId),
    ]);
  }

  Future<void> _restoreCurrentScene() async {
    final restoreVersion = _mutationVersion;
    final sceneScopeId = _activeSceneScopeId;
    final previous = _snapshotsBySceneScope[sceneScopeId];
    final restored = await _loadSceneSnapshot(sceneScopeId);
    if (restoreVersion != _mutationVersion) return;
    final latest = _snapshotsBySceneScope[sceneScopeId];
    final snapshot = identical(previous, latest) ? restored : latest;
    if (snapshot == null) return;
    _snapshot = snapshot;
    _snapshotsBySceneScope[sceneScopeId] = snapshot;
    _syncFeedbackCache(sceneScopeId, snapshot);
    _notifySnapshotListeners();
  }

  Future<StoryGenerationRunSnapshot?> _loadSceneSnapshot(
    String sceneScopeId,
  ) async {
    final restored = await _storage.load(sceneScopeId: sceneScopeId);
    if (restored == null) return null;
    var snapshot = StoryGenerationRunSnapshot.fromJson({
      for (final entry in restored.entries)
        entry.key: cloneStorageValue(entry.value),
    });
    // A compatibility snapshot may cache candidate prose for display, but a
    // V9 pointer is actionable only while its durable proof and payload still
    // exist.  Do this validation before the snapshot reaches the UI.
    final proof = snapshot.candidateProof;
    if (proof != null &&
        _generationLedger != null &&
        (!_generationLedger.hasCandidateProofAndPayload(
              runId: snapshot.runId,
              candidateRevision: proof.candidateRevision,
              candidateHash: proof.candidateHash,
            ) ||
            !_generationLedger.isRunBoundToGenerationBundle(
              runId: snapshot.runId,
              generationBundleHash: proof.generationBundleHash,
            ))) {
      snapshot = snapshot.copyWith(
        status: StoryGenerationRunStatus.failed,
        phase: StoryGenerationRunPhase.fail,
        headline: '候选证据不可用',
        summary: '候选稿的数据库证据或正文载荷已不存在，不能展示或采纳。',
        stageSummary: '候选证据缺失',
        errorDetail: 'durable-candidate-proof-missing',
        candidateProse: '',
        clearCandidateProof: true,
      );
    }
    return snapshot;
  }

  Future<void> _persistSnapshot(
    StoryGenerationRunSnapshot snapshot,
    String sceneScopeId,
  ) {
    return _storage.save({
      ...snapshot.toJson(),
      'sceneScopeId': sceneScopeId,
    }, sceneScopeId: sceneScopeId);
  }

  void _syncFeedbackCache(
    String sceneScopeId,
    StoryGenerationRunSnapshot snapshot,
  ) {
    _directorFeedbackBySceneScope[sceneScopeId] = [
      for (final message in snapshot.messages)
        if (message.kind == StoryGenerationRunMessageKind.authorFeedback &&
            message.body.trim().isNotEmpty)
          message.body.trim(),
    ];
  }

  Future<void> _setSnapshot(
    StoryGenerationRunSnapshot next, {
    String? sceneScopeId,
  }) async {
    sceneScopeId ??= _activeSceneScopeId;
    final wasActive = sceneScopeId == _activeSceneScopeId;
    if (wasActive) _mutationVersion += 1;
    final mutationVersion = _mutationVersion;
    await _persistSnapshot(next, sceneScopeId);
    _snapshotsBySceneScope[sceneScopeId] = next;
    _syncFeedbackCache(sceneScopeId, next);
    if ((!wasActive || mutationVersion == _mutationVersion) &&
        sceneScopeId == _activeSceneScopeId) {
      _snapshot = next;
      _notifySnapshotListeners();
    }
  }
}

Map<String, Object?> _asStringObjectMap(Object? value) {
  if (value is! Map) {
    return const {};
  }
  return {
    for (final entry in value.entries)
      entry.key.toString(): cloneStorageValue(entry.value),
  };
}

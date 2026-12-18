part of 'app_workspace_store.dart';

enum DeleteProjectStatus { deleted, notFound, failed }

/// Outcome of the awaitable project-deletion workflow.
class DeleteProjectResult {
  const DeleteProjectResult({
    required this.status,
    required this.projectId,
    this.error,
    this.stackTrace,
  });

  final DeleteProjectStatus status;
  final String projectId;
  final Object? error;
  final StackTrace? stackTrace;

  bool get succeeded => status == DeleteProjectStatus.deleted;
}

mixin _ProjectSceneOps on _WorkspaceFields {
  // ---------------------------------------------------------------------------
  // Project CRUD
  // ---------------------------------------------------------------------------

  ProjectRecord createProject({
    String? projectId,
    String? projectName,
    String? genre,
    String? summary,
  }) {
    final nextIndex = _nextNewProjectIndex();
    final trimmedGenre = genre?.trim() ?? '';
    final trimmedSummary = summary?.trim() ?? '';
    final project = ProjectRecord(
      id: projectId ?? generateProjectId(),
      sceneId: generateSceneId(),
      title: projectName ?? '新建项目 $nextIndex',
      genre: trimmedGenre.isEmpty ? '长篇' : trimmedGenre,
      summary: trimmedSummary,
      recentLocation: '第 1 章 / 场景 01 · 等待命名',
      lastOpenedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _projects = sortProjects([project, ..._projects]);
    _currentProjectId = project.id;
    _scenesByProjectId[_currentProjectId] = defaultScenesForProject(project);
    _initializeProjectResources(_currentProjectId);
    _commitMutation();
    _publishWorkspaceEvent(ProjectCreatedEvent(projectId: _currentProjectId));
    _publishWorkspaceEvent(
      ProjectScopeChangedEvent(
        projectId: _currentProjectId,
        sceneScopeId: currentSceneScopeId,
      ),
    );
    return project;
  }

  ProjectRecord loadSampleProject() {
    final existing = _projects
        .where((project) => project.id == 'project-yuechao')
        .firstOrNull;
    if (existing != null) {
      openProject(existing.id);
      return existing;
    }
    final sample = buildSampleProject();
    _projects = sortProjects([sample, ..._projects]);
    _currentProjectId = sample.id;
    _scenesByProjectId[sample.id] = defaultScenesForProject(sample);
    _charactersByProjectId[sample.id] = List<CharacterRecord>.from(
      defaultCharacters,
    );
    _worldNodesByProjectId[sample.id] = List<WorldNodeRecord>.from(
      defaultWorldNodes,
    );
    _auditIssuesByProjectId[sample.id] = List<AuditIssueRecord>.from(
      defaultAuditIssues,
    );
    _styleByProjectId[sample.id] = defaultStyleState();
    _auditUiByProjectId[sample.id] = const ProjectAuditUiState(
      selectedIssueId: '',
      selectedIssueIndex: 0,
      filter: AuditIssueFilter.all,
      actionFeedback: defaultAuditActionFeedback,
    );
    _commitMutation();
    _publishWorkspaceEvent(ProjectCreatedEvent(projectId: sample.id));
    _publishWorkspaceEvent(
      ProjectScopeChangedEvent(
        projectId: sample.id,
        sceneScopeId: currentSceneScopeId,
      ),
    );
    return sample;
  }

  void deleteProject(ProjectRecord project) {
    final nextProjects = _projects
        .where((candidate) => candidate.id != project.id)
        .toList(growable: false);
    if (nextProjects.length == _projects.length) {
      return;
    }
    _projects = nextProjects;
    _charactersByProjectId.remove(project.id);
    _scenesByProjectId.remove(project.id);
    _worldNodesByProjectId.remove(project.id);
    _auditIssuesByProjectId.remove(project.id);
    _styleByProjectId.remove(project.id);
    _auditUiByProjectId.remove(project.id);
    _workbenchUiByProject.remove(project.id);
    _currentProjectId = _normalizeCurrentProjectId(
      preferredProjectId: _currentProjectId == project.id
          ? null
          : _currentProjectId,
      projects: _projects,
    );
    _commitMutation();
    _publishWorkspaceEvent(ProjectDeletedEvent(projectId: project.id));
    for (final cleaner in _projectDeletionCleaners) {
      unawaited(cleaner(project.id));
    }
  }

  /// Deletes a project only after all external project cleaners complete.
  ///
  /// The legacy [deleteProject] method remains synchronous for callers that
  /// only need the in-memory projection. Product deletion flows should use
  /// this method so a cleaner failure leaves the workspace intact and the
  /// operation can be retried without duplicating work.
  Future<DeleteProjectResult> deleteProjectAndWait(ProjectRecord project) {
    final existing = _projectDeletionOperations[project.id];
    if (existing != null) return existing;
    final operation = _deleteProjectAndWait(project);
    _projectDeletionOperations[project.id] = operation;
    return operation.whenComplete(() {
      if (identical(_projectDeletionOperations[project.id], operation)) {
        _projectDeletionOperations.remove(project.id);
      }
    });
  }

  Future<DeleteProjectResult> _deleteProjectAndWait(
    ProjectRecord project,
  ) async {
    if (!_projects.any((candidate) => candidate.id == project.id)) {
      return DeleteProjectResult(
        status: DeleteProjectStatus.notFound,
        projectId: project.id,
      );
    }

    final startedAtMs = DateTime.now().millisecondsSinceEpoch;
    final existingTombstone = _projectDeletionTombstones[project.id];
    try {
      await flushPersistence();
      await _prepareProjectDeletionFlush?.call();
      await _prepareProjectDeletionBackup?.call();
      _projectDeletionTombstones[project.id] = {
        ...?existingTombstone,
        'status': 'pending',
        'startedAtMs': existingTombstone?['startedAtMs'] ?? startedAtMs,
        'lastAttemptAtMs': startedAtMs,
        'lastError': null,
      };
      _commitMutation();
      await flushPersistence();
      await Future.wait([
        for (final cleaner in _projectDeletionCleaners) cleaner(project.id),
      ]);
      await _queueWorkspaceWrite(
        () async {
          await _storage.deleteProject(
            project.id,
            _exportWorkspaceJson(withoutProject: project.id),
          );
          _removeProjectProjection(project);
          _projectDeletionTombstones.remove(project.id);
        },
        failureAction: 'workspace.delete.failed',
        projectId: project.id,
      );
    } catch (error, stackTrace) {
      _projectDeletionTombstones[project.id] = {
        ...?existingTombstone,
        'status': 'failed',
        'startedAtMs': existingTombstone?['startedAtMs'] ?? startedAtMs,
        'lastAttemptAtMs': startedAtMs,
        'lastError': error.toString(),
      };
      _commitMutation();
      return DeleteProjectResult(
        status: DeleteProjectStatus.failed,
        projectId: project.id,
        error: error,
        stackTrace: stackTrace,
      );
    }

    notifyListeners();
    _publishWorkspaceEvent(ProjectDeletedEvent(projectId: project.id));
    return DeleteProjectResult(
      status: DeleteProjectStatus.deleted,
      projectId: project.id,
    );
  }

  void _removeProjectProjection(ProjectRecord project) {
    _projects = _projects
        .where((candidate) => candidate.id != project.id)
        .toList(growable: false);
    _charactersByProjectId.remove(project.id);
    _scenesByProjectId.remove(project.id);
    _worldNodesByProjectId.remove(project.id);
    _auditIssuesByProjectId.remove(project.id);
    _styleByProjectId.remove(project.id);
    _auditUiByProjectId.remove(project.id);
    _workbenchUiByProject.remove(project.id);
    _currentProjectId = _normalizeCurrentProjectId(
      preferredProjectId: _currentProjectId == project.id
          ? null
          : _currentProjectId,
      projects: _projects,
    );
  }

  void selectProject(String projectId) {
    if (!hasProjectWithId(projectId) || _currentProjectId == projectId) {
      return;
    }
    _currentProjectId = projectId;
    _commitMutation();
    _publishWorkspaceEvent(
      ProjectScopeChangedEvent(
        projectId: _currentProjectId,
        sceneScopeId: currentSceneScopeId,
      ),
    );
  }

  void openProject(String projectId) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    var found = false;
    final nextProjects = <ProjectRecord>[];
    for (final project in _projects) {
      if (project.id == projectId) {
        found = true;
        nextProjects.add(project.copyWith(lastOpenedAtMs: nowMs));
      } else {
        nextProjects.add(project);
      }
    }
    if (!found) {
      return;
    }
    _projects = sortProjects(nextProjects);
    _currentProjectId = projectId;
    _ensureProjectResources(projectId);
    _commitMutation();
    _publishWorkspaceEvent(
      ProjectScopeChangedEvent(
        projectId: _currentProjectId,
        sceneScopeId: currentSceneScopeId,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Scene Management
  // ---------------------------------------------------------------------------

  @override
  void updateCurrentScene({
    required String sceneId,
    required String recentLocation,
  }) {
    if (_currentProjectId.isEmpty) {
      return;
    }
    final nextProjects = <ProjectRecord>[];
    var changed = false;
    for (final project in _projects) {
      if (project.id == _currentProjectId) {
        changed = true;
        final scenes = _scenesForProject(project.id);
        final sceneExists = scenes.any((scene) => scene.id == sceneId);
        _scenesByProjectId[project.id] = [
          if (!sceneExists)
            SceneRecord(
              id: sceneId,
              chapterLabel: chapterLabelFromRecentLocation(recentLocation),
              title: sceneTitleFromRecentLocation(recentLocation),
              summary: '',
            ),
          for (final scene in scenes) scene,
        ];
        nextProjects.add(
          project.copyWith(sceneId: sceneId, recentLocation: recentLocation),
        );
      } else {
        nextProjects.add(project);
      }
    }
    if (!changed) {
      return;
    }
    _projects = nextProjects;
    _commitMutation();
    _publishWorkspaceEvent(
      SceneChangedEvent(
        projectId: _currentProjectId,
        sceneId: sceneId,
        sceneScopeId: currentSceneScopeId,
      ),
    );
  }

  /// 为指定项目创建场景或重命名首个场景，不改变当前选中的项目。
  SceneRecord? createSceneInProject(
    String projectId,
    String title, {
    String? chapterLabel,
    String summary = '',
    String volumeTitle = '',
  }) {
    final project = projectById(projectId);
    if (project == null) {
      return null;
    }
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      return null;
    }
    final trimmedChapter = chapterLabel?.trim() ?? '';
    final trimmedSummary = summary.trim();
    final trimmedVolume = volumeTitle.trim();
    final outlineMatch = matchDetailedOutlineTitle(
      title: trimmedTitle,
      worldNodes: _worldNodesForProject(projectId),
    );
    final matchedSummary = outlineMatch?.body ?? '';
    final currentScenes = _scenesForProject(projectId);
    final SceneRecord created;
    if (currentScenes.length == 1 &&
        (currentScenes.single.id != project.sceneId ||
            currentScenes.single.title.trim() == '等待命名')) {
      final currentScene = currentScenes.single;
      created = currentScene.copyWith(
        chapterLabel: trimmedChapter.isEmpty
            ? currentScene.chapterLabel
            : trimmedChapter,
        title: trimmedTitle,
        summary: trimmedSummary.isNotEmpty
            ? trimmedSummary
            : (matchedSummary.isNotEmpty
                  ? matchedSummary
                  : currentScene.summary),
        volumeTitle: trimmedVolume,
      );
      _scenesByProjectId[projectId] = [created];
    } else {
      created = SceneRecord(
        id: generateSceneId(),
        chapterLabel: trimmedChapter.isEmpty
            ? nextSceneChapterLabel(currentScenes)
            : trimmedChapter,
        title: trimmedTitle,
        summary: trimmedSummary.isNotEmpty ? trimmedSummary : matchedSummary,
        volumeTitle: trimmedVolume,
      );
      _scenesByProjectId[projectId] = [...currentScenes, created];
    }
    _applyOutlineMatch(
      projectId: projectId,
      sceneId: created.id,
      match: outlineMatch,
    );
    _commitMutation();
    return created;
  }

  /// 更新指定项目的当前场景，不改变当前选中的项目。
  void updateProjectCurrentScene({
    required String projectId,
    required String sceneId,
    required String recentLocation,
  }) {
    if (!hasProjectWithId(projectId)) {
      return;
    }
    final scenes = _scenesForProject(projectId);
    final sceneExists = scenes.any((scene) => scene.id == sceneId);
    _scenesByProjectId[projectId] = [
      if (!sceneExists)
        SceneRecord(
          id: sceneId,
          chapterLabel: chapterLabelFromRecentLocation(recentLocation),
          title: sceneTitleFromRecentLocation(recentLocation),
          summary: '',
        ),
      for (final scene in scenes) scene,
    ];
    _projects = [
      for (final project in _projects)
        if (project.id == projectId)
          project.copyWith(sceneId: sceneId, recentLocation: recentLocation)
        else
          project,
    ];
    _commitMutation();
    if (projectId == _currentProjectId) {
      _publishWorkspaceEvent(
        SceneChangedEvent(
          projectId: _currentProjectId,
          sceneId: sceneId,
          sceneScopeId: currentSceneScopeId,
        ),
      );
    }
  }

  void createScene(
    String title, {
    String? chapterLabel,
    String summary = '',
    String volumeTitle = '',
    bool selectNewScene = true,
  }) {
    if (_currentProjectId.isEmpty) {
      return;
    }
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      return;
    }
    final trimmedChapter = chapterLabel?.trim() ?? '';
    final trimmedSummary = summary.trim();
    final trimmedVolume = volumeTitle.trim();
    final outlineMatch = matchDetailedOutlineTitle(
      title: trimmedTitle,
      worldNodes: _worldNodesForCurrentProject(),
    );
    final matchedSummary = outlineMatch?.body ?? '';
    final currentScenes = _scenesForCurrentProject();
    if (currentScenes.length == 1 &&
        (currentScenes.single.id != currentProject.sceneId ||
            currentScenes.single.title.trim() == '等待命名')) {
      final currentScene = currentScenes.single;
      final renamedScene = currentScene.copyWith(
        chapterLabel: trimmedChapter.isEmpty
            ? currentScene.chapterLabel
            : trimmedChapter,
        title: trimmedTitle,
        summary: trimmedSummary.isNotEmpty
            ? trimmedSummary
            : (matchedSummary.isNotEmpty
                  ? matchedSummary
                  : currentScene.summary),
        volumeTitle: trimmedVolume,
      );
      _scenesByProjectId[_currentProjectId] = [renamedScene];
      _applyOutlineMatch(
        projectId: _currentProjectId,
        sceneId: renamedScene.id,
        match: outlineMatch,
      );
      if (selectNewScene) {
        updateCurrentScene(
          sceneId: renamedScene.id,
          recentLocation: renamedScene.displayLocation,
        );
      } else {
        _commitMutation();
      }
      notifyListeners();
      return;
    }
    final sceneId = generateSceneId();
    final scene = SceneRecord(
      id: sceneId,
      chapterLabel: trimmedChapter.isEmpty
          ? nextSceneChapterLabel(currentScenes)
          : trimmedChapter,
      title: trimmedTitle,
      summary: trimmedSummary.isNotEmpty ? trimmedSummary : matchedSummary,
      volumeTitle: trimmedVolume,
    );
    _scenesByProjectId[_currentProjectId] = [...currentScenes, scene];
    _applyOutlineMatch(
      projectId: _currentProjectId,
      sceneId: scene.id,
      match: outlineMatch,
    );
    if (selectNewScene) {
      updateCurrentScene(
        sceneId: scene.id,
        recentLocation: scene.displayLocation,
      );
    } else {
      _commitMutation();
    }
    notifyListeners();
  }

  void _applyOutlineMatch({
    required String projectId,
    required String sceneId,
    required ChapterOutlineMatch? match,
  }) {
    final nodeId = match?.nodeId;
    if (nodeId == null || nodeId.isEmpty) return;
    final nodes = _worldNodesForProject(projectId);
    var linkedChanged = false;
    final updatedNodes = [
      for (final node in nodes)
        if (node.id == nodeId && !node.linkedSceneIds.contains(sceneId))
          (() {
            linkedChanged = true;
            return node.copyWith(
              linkedSceneIds: [...node.linkedSceneIds, sceneId],
            );
          })()
        else
          node,
    ];
    if (linkedChanged) {
      _worldNodesByProjectId[projectId] = updatedNodes;
    }
    final currentUi =
        _workbenchUiByProject[projectId] ?? const ProjectWorkbenchUiState();
    final pinned = Map<String, String>.from(currentUi.pinnedOutlineNodeIds)
      ..[sceneId] = nodeId;
    _workbenchUiByProject[projectId] = currentUi.copyWith(
      pinnedOutlineNodeIds: pinned,
    );
  }

  void renameCurrentScene(String title) {
    if (_currentProjectId.isEmpty) {
      return;
    }
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      return;
    }
    final currentSceneId = currentProject.sceneId;
    _scenesByProjectId[_currentProjectId] = [
      for (final scene in _scenesForCurrentProject())
        if (scene.id == currentSceneId)
          scene.copyWith(title: trimmedTitle)
        else
          scene,
    ];
    updateCurrentScene(
      sceneId: currentSceneId,
      recentLocation: '${currentScene.chapterLabel} · $trimmedTitle',
    );
  }

  void updateCurrentSceneChapterLabel(String chapterLabel) {
    if (_currentProjectId.isEmpty) {
      return;
    }
    final trimmedLabel = chapterLabel.trim();
    if (trimmedLabel.isEmpty) {
      return;
    }
    final sceneSuffix = currentScene.locationParts.sceneLabel;
    final submittedParts = SceneLocationParts.fromLabel(trimmedLabel);
    final keepSceneSuffix =
        submittedParts.sceneLabel.isEmpty &&
        sceneSuffix.isNotEmpty &&
        currentScene.title.trim() != '等待命名' &&
        !_titleLooksLikeChapterHeading(currentScene.title);
    final nextLabel =
        submittedParts.sceneLabel.isNotEmpty ||
            sceneSuffix.isEmpty ||
            !keepSceneSuffix
        ? submittedParts.fullLabel
        : '${submittedParts.chapterLabel} / $sceneSuffix';
    final currentSceneId = currentProject.sceneId;
    _scenesByProjectId[_currentProjectId] = [
      for (final scene in _scenesForCurrentProject())
        if (scene.id == currentSceneId)
          scene.copyWith(chapterLabel: nextLabel)
        else
          scene,
    ];
    updateCurrentScene(
      sceneId: currentSceneId,
      recentLocation: '$nextLabel · ${currentScene.title}',
    );
  }

  void updateCurrentSceneSummary(String summary) {
    if (_currentProjectId.isEmpty) {
      return;
    }
    final trimmedSummary = summary.trim();
    final nextSummary = trimmedSummary.isEmpty
        ? '等待补充目标、冲突和收束条件。'
        : trimmedSummary;
    final currentSceneId = currentProject.sceneId;
    _scenesByProjectId[_currentProjectId] = [
      for (final scene in _scenesForCurrentProject())
        if (scene.id == currentSceneId)
          scene.copyWith(summary: nextSummary)
        else
          scene,
    ];
    _commitMutation();
  }

  void moveCurrentSceneUp() {
    if (_currentProjectId.isEmpty) {
      return;
    }
    final currentScenes = _scenesForCurrentProject();
    final currentIndex = currentScenes.indexWhere(
      (scene) => scene.id == currentProject.sceneId,
    );
    if (currentIndex <= 0) {
      return;
    }
    final reordered = List<SceneRecord>.from(currentScenes);
    final target = reordered.removeAt(currentIndex);
    reordered.insert(currentIndex - 1, target);
    _scenesByProjectId[_currentProjectId] = reordered;
    _commitMutation();
  }

  void moveCurrentSceneDown() {
    if (_currentProjectId.isEmpty) {
      return;
    }
    final currentScenes = _scenesForCurrentProject();
    final currentIndex = currentScenes.indexWhere(
      (scene) => scene.id == currentProject.sceneId,
    );
    if (currentIndex == -1 || currentIndex >= currentScenes.length - 1) {
      return;
    }
    final reordered = List<SceneRecord>.from(currentScenes);
    final target = reordered.removeAt(currentIndex);
    reordered.insert(currentIndex + 1, target);
    _scenesByProjectId[_currentProjectId] = reordered;
    _commitMutation();
  }

  void deleteCurrentScene() {
    if (!canDeleteCurrentScene) {
      return;
    }
    final projectId = _currentProjectId;
    final currentSceneId = currentProject.sceneId;
    final remaining = [
      for (final scene in _scenesForCurrentProject())
        if (scene.id != currentSceneId) scene,
    ];
    if (remaining.isEmpty) {
      return;
    }
    _scenesByProjectId[projectId] = remaining;
    _charactersByProjectId[projectId] = [
      for (final character in _charactersForProject(projectId))
        character.copyWith(
          linkedSceneIds: [
            for (final sceneId in character.linkedSceneIds)
              if (sceneId != currentSceneId) sceneId,
          ],
        ),
    ];
    _worldNodesByProjectId[projectId] = [
      for (final node in _worldNodesForProject(projectId))
        node.copyWith(
          linkedSceneIds: [
            for (final sceneId in node.linkedSceneIds)
              if (sceneId != currentSceneId) sceneId,
          ],
        ),
    ];
    final ui = _workbenchUiForProject(projectId);
    if (ui.writingPositions.containsKey(currentSceneId) ||
        ui.pinnedOutlineNodeIds.containsKey(currentSceneId)) {
      final positions = Map<String, WritingPositionRecord>.from(
        ui.writingPositions,
      )..remove(currentSceneId);
      final pinned = Map<String, String>.from(ui.pinnedOutlineNodeIds)
        ..remove(currentSceneId);
      _setWorkbenchUiForProject(
        projectId,
        ui.copyWith(writingPositions: positions, pinnedOutlineNodeIds: pinned),
      );
    }
    updateCurrentScene(
      sceneId: remaining.first.id,
      recentLocation: remaining.first.displayLocation,
    );
  }

  // ---------------------------------------------------------------------------
  // Initialize Resources (used by createProject)
  // ---------------------------------------------------------------------------

  void _initializeProjectResources(String targetProjectId) {
    _charactersByProjectId[targetProjectId] = <CharacterRecord>[];
    _scenesByProjectId[targetProjectId] = defaultScenesForProject(
      projectById(targetProjectId) ?? currentProject,
    );
    _worldNodesByProjectId[targetProjectId] = <WorldNodeRecord>[];
    _auditIssuesByProjectId[targetProjectId] = <AuditIssueRecord>[];
    _styleByProjectId[targetProjectId] = _styleStateForProject(targetProjectId);
    _auditUiByProjectId[targetProjectId] = _auditUiStateForProject(
      targetProjectId,
    );
    _workbenchUiByProject[targetProjectId] = const ProjectWorkbenchUiState();
  }

  int _nextNewProjectIndex() {
    final pattern = RegExp(r'^新建项目\s+(\d+)$');
    var maxIndex = 0;
    for (final project in _projects) {
      final match = pattern.firstMatch(project.title.trim());
      if (match == null) {
        continue;
      }
      final index = int.tryParse(match.group(1) ?? '');
      if (index != null && index > maxIndex) {
        maxIndex = index;
      }
    }
    return maxIndex + 1;
  }

  bool _titleLooksLikeChapterHeading(String title) {
    return RegExp(r'^第[一二三四五六七八九十百千万零〇两0-9]+章').hasMatch(title.trim());
  }
}

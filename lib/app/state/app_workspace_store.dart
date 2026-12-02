import 'dart:async';
import 'dart:convert';

import '../events/app_domain_events.dart';
import '../events/app_event_bus.dart';
import 'app_store_listenable.dart';
import 'app_workspace_storage.dart';
import 'persist_guard.dart';
import 'workspace_codec_utils.dart';
import 'workspace_types.dart';

export 'workspace_types.dart';

part 'workspace_codec.dart';
part 'workspace_project_scene_ops.dart';
part 'workspace_resource_style_ops.dart';
part 'workspace_audit_transfer_ops.dart';
part 'workspace_facades/workspace_facades.dart';

// ============================================================================
// Fields & Infrastructure Mixin
// ============================================================================

mixin _WorkspaceFields on AppStoreListenable {
  // -------------------------------------------------------------------------
  // Abstract Fields
  // -------------------------------------------------------------------------

  AppWorkspaceStorage get _storage;
  Iterable<Future<void> Function(String projectId)>
  get _projectDeletionCleaners;
  Future<void> Function()? get _prepareProjectDeletionFlush;
  Future<void> Function()? get _prepareProjectDeletionBackup;

  abstract List<ProjectRecord> _projects;
  abstract Map<String, List<CharacterRecord>> _charactersByProjectId;
  abstract Map<String, List<SceneRecord>> _scenesByProjectId;
  abstract Map<String, List<WorldNodeRecord>> _worldNodesByProjectId;
  abstract Map<String, List<AuditIssueRecord>> _auditIssuesByProjectId;
  abstract Map<String, ProjectStyleState> _styleByProjectId;
  abstract Map<String, ProjectAuditUiState> _auditUiByProjectId;

  /// Durable deletion intent keyed by project id. A tombstone is retained
  /// until all external project cleaners have completed, so a crash or a
  /// transient cleaner failure cannot silently lose the retry intent.
  abstract Map<String, Map<String, Object?>> _projectDeletionTombstones;
  abstract String _currentProjectId;
  abstract ProjectTransferState _projectTransferState;
  abstract bool _hasLocalMutations;
  Future<void> _persistenceTail = Future<void>.value();
  final Map<String, Future<DeleteProjectResult>> _projectDeletionOperations =
      <String, Future<DeleteProjectResult>>{};
  AppEventBus? get _eventBus;

  // -------------------------------------------------------------------------
  // Abstract Methods (implemented in domain mixins)
  // -------------------------------------------------------------------------

  // ignore: unused_element
  Future<void> _restore();
  Future<void> _persist();
  void _ensureProjectResources(String projectId);
  void updateCurrentScene({
    required String sceneId,
    required String recentLocation,
  });

  // -------------------------------------------------------------------------
  // Public Getters
  // -------------------------------------------------------------------------

  List<ProjectRecord> get projects => List.unmodifiable(_projects);
  List<String> get pendingProjectDeletionIds =>
      List.unmodifiable(_projectDeletionTombstones.keys);
  List<CharacterRecord> get characters =>
      List.unmodifiable(_charactersForCurrentProject());
  List<SceneRecord> get scenes => List.unmodifiable(_scenesForCurrentProject());
  List<WorldNodeRecord> get worldNodes =>
      List.unmodifiable(_worldNodesForCurrentProject());
  List<AuditIssueRecord> get auditIssues =>
      List.unmodifiable(_auditIssuesForCurrentProject());
  StyleInputMode get styleInputMode => _styleStateForCurrentProject().inputMode;
  int get styleIntensity => _styleStateForCurrentProject().intensity;
  String get styleBindingFeedback =>
      _styleStateForCurrentProject().bindingFeedback;
  Map<String, Object?> get styleQuestionnaireDraft => Map<String, Object?>.from(
    _styleStateForCurrentProject().questionnaireDraft,
  );
  String get styleJsonDraft => _styleStateForCurrentProject().jsonDraft;
  List<StyleProfileRecord> get styleProfiles =>
      List.unmodifiable(_styleStateForCurrentProject().profiles);
  String get selectedStyleProfileId =>
      _styleStateForCurrentProject().selectedProfileId;
  StyleProfileRecord? get selectedStyleProfile {
    final profiles = styleProfiles;
    if (profiles.isEmpty) {
      return null;
    }
    final selectedId = selectedStyleProfileId;
    for (final profile in profiles) {
      if (profile.id == selectedId) {
        return profile;
      }
    }
    return profiles.first;
  }

  StyleWorkflowState get styleWorkflowState =>
      _styleStateForCurrentProject().workflowState;
  String get styleWorkflowMessage =>
      _styleStateForCurrentProject().workflowMessage;
  List<String> get styleWarningMessages =>
      List.unmodifiable(_styleStateForCurrentProject().warningMessages);
  ProjectTransferState get projectTransferState => _projectTransferState;
  String get currentProjectId => _currentProjectId;
  ProjectRecord? get currentProjectOrNull {
    final projectList = projects;
    return projectById(_currentProjectId) ??
        (projectList.isEmpty ? null : projectList.first);
  }

  ProjectRecord get currentProject {
    final project = projectById(_currentProjectId);
    if (project != null) {
      return project;
    }
    if (_projects.isEmpty) {
      return const ProjectRecord(
        id: '',
        sceneId: '',
        title: '新建项目',
        genre: '',
        summary: '',
        recentLocation: '',
        lastOpenedAtMs: 0,
      );
    }
    return _projects.first;
  }

  String get currentProjectBreadcrumb =>
      '${currentProject.title} / ${currentProject.displayRecentLocation}';
  SceneRecord? get currentSceneOrNull {
    final project = currentProjectOrNull;
    if (project == null) {
      return null;
    }
    final byId = sceneById(_currentProjectId, project.sceneId);
    if (byId != null) {
      return byId;
    }
    final scenesForProject = _scenesForProject(project.id);
    if (scenesForProject.isNotEmpty) {
      return scenesForProject.first;
    }
    final fallbackScenes = defaultScenesForProject(project);
    if (fallbackScenes.isNotEmpty) {
      return fallbackScenes.first;
    }
    return null;
  }

  String get currentSceneScopeId {
    final project = currentProjectOrNull;
    return project == null ? '' : '${project.id}::${project.sceneId}';
  }

  SceneRecord get currentScene => currentSceneOrNull ?? _currentSceneFallback();

  SceneRecord _currentSceneFallback() {
    final project = currentProjectOrNull;
    if (project == null) {
      return const SceneRecord(
        id: '',
        chapterLabel: '',
        title: '',
        summary: '',
      );
    }
    final scenesForProject = _scenesForProject(project.id);
    if (scenesForProject.isNotEmpty) {
      return scenesForProject.first;
    }
    final fallbackScenes = defaultScenesForProject(project);
    if (fallbackScenes.isNotEmpty) {
      return fallbackScenes.first;
    }
    return SceneRecord(
      id: project.sceneId,
      chapterLabel: '',
      title: '',
      summary: '',
    );
  }

  int get selectedAuditIssueIndex =>
      _auditSelectionIndexForProject(_currentProjectId);
  AuditIssueRecord? get selectedAuditIssueOrNull {
    final issues = auditIssues;
    if (issues.isEmpty) {
      return null;
    }
    final index = selectedAuditIssueIndex;
    return index < 0 || index >= issues.length ? issues.first : issues[index];
  }

  AuditIssueRecord get selectedAuditIssue =>
      selectedAuditIssueOrNull ?? const AuditIssueRecord(id: '');
  AuditIssueFilter get auditIssueFilter =>
      _selectedAuditStateForCurrentProject().filter;
  List<AuditIssueRecord> get filteredAuditIssues {
    final filter = auditIssueFilter;
    if (filter == AuditIssueFilter.all) {
      return auditIssues;
    }
    return [
      for (final issue in auditIssues)
        if (issue.status.name == filter.name) issue,
    ];
  }

  String get auditActionFeedback =>
      _selectedAuditStateForCurrentProject().actionFeedback;

  bool get canDeleteCurrentScene => scenes.length > 1;

  // -------------------------------------------------------------------------
  // Query Methods
  // -------------------------------------------------------------------------

  bool hasProjectWithId(String projectId) =>
      _projects.any((project) => project.id == projectId);

  ProjectRecord? projectById(String projectId) {
    for (final project in _projects) {
      if (project.id == projectId) {
        return project;
      }
    }
    return null;
  }

  SceneRecord? sceneById(String projectId, String sceneId) {
    for (final scene in _scenesForProject(projectId)) {
      if (scene.id == sceneId) {
        return scene;
      }
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // Export
  // -------------------------------------------------------------------------

  Map<String, Object?> exportJson() {
    return {
      'projects': [for (final project in _projects) project.toJson()],
      'charactersByProject': {
        for (final entry in _charactersByProjectId.entries)
          entry.key: [for (final character in entry.value) character.toJson()],
      },
      'scenesByProject': {
        for (final entry in _scenesByProjectId.entries)
          entry.key: [for (final scene in entry.value) scene.toJson()],
      },
      'worldNodesByProject': {
        for (final entry in _worldNodesByProjectId.entries)
          entry.key: [for (final node in entry.value) node.toJson()],
      },
      'auditIssuesByProject': {
        for (final entry in _auditIssuesByProjectId.entries)
          entry.key: [for (final issue in entry.value) issue.toJson()],
      },
      'projectStyles': {
        for (final entry in _styleByProjectId.entries)
          entry.key: entry.value.toJson(),
      },
      'projectAuditStates': {
        for (final entry in _auditUiByProjectId.entries)
          entry.key: entry.value.toJson(),
      },
      'projectDeletionTombstones': {
        for (final entry in _projectDeletionTombstones.entries)
          entry.key: Map<String, Object?>.from(entry.value),
      },
      'projectTransferState': _projectTransferState.name,
      'currentProjectId': _currentProjectId,
    };
  }

  Map<String, Object?> exportCurrentProjectJson() {
    final project = currentProject;
    return {
      'projects': [project.toJson()],
      'charactersByProject': {
        project.id: [
          for (final character in _charactersForProject(project.id))
            character.toJson(),
        ],
      },
      'scenesByProject': {
        project.id: [
          for (final scene in _scenesForProject(project.id)) scene.toJson(),
        ],
      },
      'worldNodesByProject': {
        project.id: [
          for (final node in _worldNodesForProject(project.id)) node.toJson(),
        ],
      },
      'auditIssuesByProject': {
        project.id: [
          for (final issue in _auditIssuesForProject(project.id))
            issue.toJson(),
        ],
      },
      'projectStyles': {project.id: _styleStateForProject(project.id).toJson()},
      'projectAuditStates': {
        project.id: _auditUiStateForProject(project.id).toJson(),
      },
      'projectTransferState': ProjectTransferState.ready.name,
      'currentProjectId': project.id,
    };
  }

  // -------------------------------------------------------------------------
  // Core Infrastructure
  // -------------------------------------------------------------------------

  void _commitMutation() {
    _hasLocalMutations = true;
    // A failed write must not poison the serial queue permanently. The next
    // user mutation is an explicit retry and should be allowed to persist the
    // newest full snapshot after the failure notification has been emitted.
    final next = _persistenceTail
        .catchError((Object _) {})
        .then(
          (_) => safePersist(
            _persist,
            eventBus: _eventBus,
            rethrowOnFailure: true,
          ),
        );
    _persistenceTail = next;
    unawaited(next);
    notifyListeners();
  }

  @override
  Future<void> flushPersistence() => _persistenceTail;

  void _publishWorkspaceEvent(AppDomainEvent event) {
    final bus = _eventBus;
    if (bus == null) {
      return;
    }
    try {
      bus.publish(event);
    } on StateError {
      // Event delivery should not break workspace mutations.
    }
  }

  String _normalizeCurrentProjectId({
    required String? preferredProjectId,
    required List<ProjectRecord> projects,
  }) {
    if (projects.isEmpty) {
      return '';
    }
    if (preferredProjectId != null &&
        projects.any((project) => project.id == preferredProjectId)) {
      return preferredProjectId;
    }
    return projects.first.id;
  }

  // -------------------------------------------------------------------------
  // Internal Accessors
  // -------------------------------------------------------------------------

  List<CharacterRecord> _charactersForCurrentProject() =>
      _charactersForProject(_currentProjectId);

  List<CharacterRecord> _charactersForProject(String projectId) =>
      List<CharacterRecord>.from(_charactersByProjectId[projectId] ?? const []);

  List<SceneRecord> _scenesForCurrentProject() =>
      _scenesForProject(_currentProjectId);

  List<SceneRecord> _scenesForProject(String projectId) =>
      List<SceneRecord>.from(
        _scenesByProjectId[projectId] ??
            defaultScenesForProject(projectById(projectId) ?? currentProject),
      );

  List<WorldNodeRecord> _worldNodesForCurrentProject() =>
      _worldNodesForProject(_currentProjectId);

  List<WorldNodeRecord> _worldNodesForProject(String projectId) =>
      List<WorldNodeRecord>.from(_worldNodesByProjectId[projectId] ?? const []);

  List<AuditIssueRecord> _auditIssuesForCurrentProject() =>
      _auditIssuesForProject(_currentProjectId);

  List<AuditIssueRecord> _auditIssuesForProject(String projectId) =>
      List<AuditIssueRecord>.from(
        _auditIssuesByProjectId[projectId] ?? defaultAuditIssues,
      );

  ProjectStyleState _styleStateForCurrentProject() =>
      _styleStateForProject(_currentProjectId);

  ProjectStyleState _styleStateForProject(String projectId) =>
      _styleByProjectId[projectId] ?? defaultStyleState();

  ProjectAuditUiState _selectedAuditStateForCurrentProject() =>
      _auditUiStateForProject(_currentProjectId);

  ProjectAuditUiState _auditUiStateForProject(String projectId) {
    final issues = _auditIssuesForProject(projectId);
    final state =
        _auditUiByProjectId[projectId] ??
        const ProjectAuditUiState(
          selectedIssueId: '',
          selectedIssueIndex: 0,
          filter: AuditIssueFilter.all,
          actionFeedback: defaultAuditActionFeedback,
        );
    if (issues.isEmpty) {
      return state.copyWith(selectedIssueId: '', selectedIssueIndex: 0);
    }
    final indexById = issues.indexWhere(
      (issue) => issue.id == state.selectedIssueId,
    );
    final resolvedIndex = indexById == -1
        ? state.selectedIssueIndex.clamp(0, issues.length - 1)
        : indexById;
    final resolvedId = issues[resolvedIndex].id;
    if (resolvedIndex == state.selectedIssueIndex &&
        resolvedId == state.selectedIssueId) {
      return state;
    }
    return state.copyWith(
      selectedIssueId: resolvedId,
      selectedIssueIndex: resolvedIndex,
    );
  }

  int _auditSelectionIndexForProject(String projectId) =>
      _auditUiStateForProject(projectId).selectedIssueIndex;
}

// ============================================================================
// Concrete Store
// ============================================================================

class AppWorkspaceStore extends AppStoreListenable
    with
        _WorkspaceFields,
        _WorkspaceCodec,
        _ProjectSceneOps,
        _ResourceStyleOps,
        _AuditTransferOps {
  AppWorkspaceStore({
    AppWorkspaceStorage? storage,
    AppEventBus? eventBus,
    Iterable<Future<void> Function(String projectId)> projectDeletionCleaners =
        const [],
    Future<void> Function()? prepareProjectDeletionFlush,
    Future<void> Function()? prepareProjectDeletionBackup,
  }) : _storage = storage ?? createDefaultAppWorkspaceStorage(),
       _eventBus = eventBus,
       _projectDeletionCleaners = projectDeletionCleaners,
       _prepareProjectDeletionFlush = prepareProjectDeletionFlush,
       _prepareProjectDeletionBackup = prepareProjectDeletionBackup,
       _projects = sortProjects(buildDefaultProjects()),
       _charactersByProjectId = buildDefaultProjectCharacters(
         buildDefaultProjects(),
       ),
       _scenesByProjectId = buildDefaultProjectScenes(buildDefaultProjects()),
       _worldNodesByProjectId = buildDefaultProjectWorldNodes(
         buildDefaultProjects(),
       ),
       _auditIssuesByProjectId = buildDefaultProjectAuditIssues(
         buildDefaultProjects(),
       ),
       _styleByProjectId = buildDefaultProjectStyles(buildDefaultProjects()),
       _auditUiByProjectId = buildDefaultProjectAuditUi(buildDefaultProjects()),
       _currentProjectId = (() {
         final projects = sortProjects(buildDefaultProjects());
         return projects.isEmpty ? '' : projects.first.id;
       })() {
    _restore();
  }

  WorkspaceProjectSceneFacade get projectSceneFacade =>
      _AppWorkspaceProjectSceneFacade(this);

  WorkspaceResourceLibraryFacade get resourceLibraryFacade =>
      _AppWorkspaceResourceLibraryFacade(this);

  WorkspaceStyleFacade get styleFacade => _AppWorkspaceStyleFacade(this);

  WorkspaceAuditFacade get auditFacade => _AppWorkspaceAuditFacade(this);

  void updateSceneWritingStatus({
    required String sceneId,
    required SceneWritingStatus status,
  }) {
    if (_setSceneWritingStatus(sceneId, status)) _commitMutation();
  }

  bool _setSceneWritingStatus(String sceneId, SceneWritingStatus status) {
    final scenes = _scenesForCurrentProject();
    final index = scenes.indexWhere((scene) => scene.id == sceneId);
    if (index == -1 || scenes[index].writingStatus == status) return false;

    scenes[index] = scenes[index].copyWith(writingStatus: status);
    _scenesByProjectId[_currentProjectId] = scenes;
    return true;
  }

  SceneRecord? _sceneBeforeLocationChange;

  // Scene location edits rebuild the record. Carry its status into the same
  // mutation so listeners and storage both see the updated location and status.
  void _preserveSceneWritingStatus(String sceneId, void Function() update) {
    if (_sceneBeforeLocationChange != null) {
      update();
      return;
    }
    _sceneBeforeLocationChange = sceneById(_currentProjectId, sceneId);
    try {
      update();
    } finally {
      _sceneBeforeLocationChange = null;
    }
  }

  @override
  void _commitMutation() {
    final previousScene = _sceneBeforeLocationChange;
    _sceneBeforeLocationChange = null;
    if (previousScene != null) {
      _setSceneWritingStatus(previousScene.id, previousScene.writingStatus);
    }
    super._commitMutation();
  }

  @override
  void updateCurrentScene({
    required String sceneId,
    required String recentLocation,
  }) => _preserveSceneWritingStatus(
    sceneId,
    () => super.updateCurrentScene(
      sceneId: sceneId,
      recentLocation: recentLocation,
    ),
  );

  @override
  void createScene(String title) => _preserveSceneWritingStatus(
    currentProject.sceneId,
    () => super.createScene(title),
  );

  @override
  void renameCurrentScene(String title) => _preserveSceneWritingStatus(
    currentProject.sceneId,
    () => super.renameCurrentScene(title),
  );

  @override
  void updateCurrentSceneChapterLabel(String chapterLabel) {
    _preserveSceneWritingStatus(
      currentProject.sceneId,
      () => super.updateCurrentSceneChapterLabel(chapterLabel),
    );
  }

  @override
  final AppWorkspaceStorage _storage;

  @override
  final AppEventBus? _eventBus;

  @override
  final Iterable<Future<void> Function(String projectId)>
  _projectDeletionCleaners;

  @override
  final Future<void> Function()? _prepareProjectDeletionFlush;

  @override
  final Future<void> Function()? _prepareProjectDeletionBackup;

  @override
  List<ProjectRecord> _projects;

  @override
  Map<String, List<CharacterRecord>> _charactersByProjectId;

  @override
  Map<String, List<SceneRecord>> _scenesByProjectId;

  @override
  Map<String, List<WorldNodeRecord>> _worldNodesByProjectId;

  @override
  Map<String, List<AuditIssueRecord>> _auditIssuesByProjectId;

  @override
  Map<String, ProjectStyleState> _styleByProjectId;

  @override
  Map<String, ProjectAuditUiState> _auditUiByProjectId;

  @override
  Map<String, Map<String, Object?>> _projectDeletionTombstones = {};

  @override
  String _currentProjectId;

  @override
  ProjectTransferState _projectTransferState = ProjectTransferState.ready;

  @override
  bool _hasLocalMutations = false;
}

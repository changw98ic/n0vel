import 'dart:async';
import 'dart:convert';

import '../../domain/chapter_outline_matcher.dart';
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
  abstract Map<String, ProjectWorkbenchUiState> _workbenchUiByProject;

  /// Durable deletion intent keyed by project id. A tombstone is retained
  /// until all external project cleaners have completed, so a crash or a
  /// transient cleaner failure cannot silently lose the retry intent.
  abstract Map<String, Map<String, Object?>> _projectDeletionTombstones;
  abstract String _currentProjectId;
  abstract ProjectTransferState _projectTransferState;
  abstract bool _hasLocalMutations;
  Future<void> _persistenceTail = Future<void>.value();
  Future<void>? _pendingFullSave;
  Completer<void>? _pendingFullSaveCompleter;
  Timer? _fullSaveTimer;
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

  WritingPositionRecord? writingPositionForScene(String sceneId) =>
      _workbenchUiForProject(_currentProjectId).writingPositions[sceneId];

  String? pinnedOutlineNodeIdForScene(String sceneId) =>
      _workbenchUiForProject(_currentProjectId).pinnedOutlineNodeIds[sceneId];

  void saveWritingPosition({
    String? projectId,
    required String sceneId,
    required int caretOffset,
    required double scrollOffset,
  }) {
    final targetProjectId = projectId ?? _currentProjectId;
    if (targetProjectId.isEmpty || sceneId.isEmpty) return;
    if (!hasProjectWithId(targetProjectId)) return;
    final safeCaret = caretOffset < 0 ? 0 : caretOffset;
    final safeScroll = scrollOffset.isFinite && scrollOffset > 0
        ? scrollOffset
        : 0.0;
    final current = _workbenchUiForProject(targetProjectId);
    final existing = current.writingPositions[sceneId];
    if (existing != null &&
        existing.caretOffset == safeCaret &&
        existing.scrollOffset == safeScroll) {
      return;
    }
    final positions =
        Map<String, WritingPositionRecord>.from(current.writingPositions)
          ..[sceneId] = WritingPositionRecord(
            caretOffset: safeCaret,
            scrollOffset: safeScroll,
          );
    _setWorkbenchUiForProject(
      targetProjectId,
      current.copyWith(writingPositions: positions),
    );
    _commitMutation();
  }

  void setPinnedOutlineNodeId({required String sceneId, String? nodeId}) {
    final projectId = _currentProjectId;
    if (projectId.isEmpty || sceneId.isEmpty) return;
    final current = _workbenchUiForProject(projectId);
    final existing = current.pinnedOutlineNodeIds[sceneId];
    final nextNodeId = nodeId?.trim() ?? '';
    if (nextNodeId.isEmpty) {
      if (existing == null) return;
      final next = Map<String, String>.from(current.pinnedOutlineNodeIds)
        ..remove(sceneId);
      _setWorkbenchUiForProject(
        projectId,
        current.copyWith(pinnedOutlineNodeIds: next),
      );
    } else {
      if (existing == nextNodeId) return;
      final next = Map<String, String>.from(current.pinnedOutlineNodeIds)
        ..[sceneId] = nextNodeId;
      _setWorkbenchUiForProject(
        projectId,
        current.copyWith(pinnedOutlineNodeIds: next),
      );
    }
    _commitMutation();
  }

  void _setWorkbenchUiForProject(
    String projectId,
    ProjectWorkbenchUiState state,
  ) {
    if (state.isEmpty) {
      _workbenchUiByProject.remove(projectId);
    } else {
      _workbenchUiByProject[projectId] = state;
    }
  }

  ProjectWorkbenchUiState _workbenchUiForProject(String projectId) =>
      _workbenchUiByProject[projectId] ?? const ProjectWorkbenchUiState();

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

  Map<String, Object?> exportJson() => _exportWorkspaceJson();

  Map<String, Object?> _exportWorkspaceJson({String? withoutProject}) {
    final projects = withoutProject == null
        ? _projects
        : _projects.where((project) => project.id != withoutProject).toList();
    return {
      'projects': [for (final project in projects) project.toJson()],
      'charactersByProject': {
        for (final entry in _charactersByProjectId.entries)
          if (entry.key != withoutProject)
            entry.key: [
              for (final character in entry.value) character.toJson(),
            ],
      },
      'scenesByProject': {
        for (final entry in _scenesByProjectId.entries)
          if (entry.key != withoutProject)
            entry.key: [for (final scene in entry.value) scene.toJson()],
      },
      'worldNodesByProject': {
        for (final entry in _worldNodesByProjectId.entries)
          if (entry.key != withoutProject)
            entry.key: [for (final node in entry.value) node.toJson()],
      },
      'auditIssuesByProject': {
        for (final entry in _auditIssuesByProjectId.entries)
          if (entry.key != withoutProject)
            entry.key: [for (final issue in entry.value) issue.toJson()],
      },
      'projectStyles': {
        for (final entry in _styleByProjectId.entries)
          if (entry.key != withoutProject) entry.key: entry.value.toJson(),
      },
      'projectAuditStates': {
        for (final entry in _auditUiByProjectId.entries)
          if (entry.key != withoutProject) entry.key: entry.value.toJson(),
      },
      'projectWorkbenchUi': {
        for (final entry in _workbenchUiByProject.entries)
          if (entry.key != withoutProject && !entry.value.isEmpty)
            entry.key: entry.value.toJson(),
      },
      'projectDeletionTombstones': {
        for (final entry in _projectDeletionTombstones.entries)
          if (entry.key != withoutProject)
            entry.key: Map<String, Object?>.from(entry.value),
      },
      'projectTransferState': _projectTransferState.name,
      'currentProjectId': _currentProjectId == withoutProject
          ? _normalizeCurrentProjectId(
              preferredProjectId: null,
              projects: projects,
            )
          : _currentProjectId,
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
      'projectWorkbenchUi': {
        if (!_workbenchUiForProject(project.id).isEmpty)
          project.id: _workbenchUiForProject(project.id).toJson(),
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
    saveCurrentWorkspace().ignore();
    notifyListeners();
  }

  Future<void> saveCurrentWorkspace() {
    final pending = _pendingFullSave;
    if (pending != null) {
      return pending;
    }
    final completer = Completer<void>();
    final pendingFuture = completer.future;
    _pendingFullSave = pendingFuture;
    _pendingFullSaveCompleter = completer;
    // Defer to the next event-loop turn so a synchronous burst of mutations
    // (for example a bulk import creating hundreds of chapters) produces one
    // full-snapshot write instead of one write per mutation.
    _fullSaveTimer = Timer(Duration.zero, () {
      _fullSaveTimer = null;
      _enqueueFullSave(completer);
    });
    return pendingFuture;
  }

  void _enqueueFullSave(Completer<void> completer) {
    final write = _queueWorkspaceWrite(() async {
      // Clear before building the snapshot so mutations that happen while this
      // write is in flight queue a trailing save for the newest state instead
      // of being swallowed by the snapshot already being written.
      _pendingFullSave = null;
      _pendingFullSaveCompleter = null;
      await _persist();
    }, failureAction: 'workspace.save.failed');
    write.then(
      (_) {
        if (!completer.isCompleted) {
          completer.complete();
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
    );
  }

  Future<void> _queueWorkspaceWrite(
    Future<void> Function() write, {
    required String failureAction,
    String? projectId,
  }) {
    // A failed write must not poison the serial queue permanently. The next
    // user mutation is an explicit retry and should be allowed to persist the
    // newest full snapshot after the failure notification has been emitted.
    final next = _persistenceTail
        .catchError((Object _) {})
        .then(
          (_) => safePersist(
            write,
            eventBus: _eventBus,
            rethrowOnFailure: true,
            failureAction: failureAction,
            projectId: projectId,
          ),
        );
    return _persistenceTail = next;
  }

  @override
  Future<void> flushPersistence() {
    final timer = _fullSaveTimer;
    if (timer != null) {
      timer.cancel();
      _fullSaveTimer = null;
      final completer = _pendingFullSaveCompleter;
      if (completer != null) {
        _enqueueFullSave(completer);
      }
    }
    return _persistenceTail;
  }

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
        _auditIssuesByProjectId[projectId] ?? const [],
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
        _AuditTransferOps
    implements
        WorkspaceProjectSceneFacade,
        WorkspaceResourceLibraryFacade,
        WorkspaceStyleFacade,
        WorkspaceAuditFacade {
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
       _workbenchUiByProject = {},
       _currentProjectId = (() {
         final projects = sortProjects(buildDefaultProjects());
         return projects.isEmpty ? '' : projects.first.id;
       })() {
    _restore();
  }

  WorkspaceProjectSceneFacade get projectSceneFacade => this;

  WorkspaceResourceLibraryFacade get resourceLibraryFacade => this;

  WorkspaceStyleFacade get styleFacade => this;

  WorkspaceAuditFacade get auditFacade => this;

  @override
  void updateSceneWritingStatus({
    required String sceneId,
    required SceneWritingStatus status,
  }) {
    final scenes = _scenesForCurrentProject();
    final index = scenes.indexWhere((scene) => scene.id == sceneId);
    if (index == -1 || scenes[index].writingStatus == status) return;

    scenes[index] = scenes[index].copyWith(writingStatus: status);
    _scenesByProjectId[_currentProjectId] = scenes;
    _commitMutation();
  }

  void updateSceneSummary({required String sceneId, required String summary}) {
    final scenes = _scenesForCurrentProject();
    final index = scenes.indexWhere((scene) => scene.id == sceneId);
    final trimmed = summary.trim();
    if (index == -1 || scenes[index].summary == trimmed) return;

    scenes[index] = scenes[index].copyWith(summary: trimmed);
    _scenesByProjectId[_currentProjectId] = scenes;
    _commitMutation();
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
  Map<String, ProjectWorkbenchUiState> _workbenchUiByProject;

  @override
  Map<String, Map<String, Object?>> _projectDeletionTombstones = {};

  @override
  String _currentProjectId;

  @override
  ProjectTransferState _projectTransferState = ProjectTransferState.ready;

  @override
  bool _hasLocalMutations = false;
}

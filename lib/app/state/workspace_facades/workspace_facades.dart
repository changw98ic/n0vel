part of '../app_workspace_store.dart';

abstract interface class WorkspaceProjectSceneFacade {
  List<ProjectRecord> get projects;
  String get currentProjectId;
  ProjectRecord? get currentProjectOrNull;
  ProjectRecord get currentProject;
  String get currentProjectBreadcrumb;
  List<SceneRecord> get scenes;
  SceneRecord? get currentSceneOrNull;
  SceneRecord get currentScene;
  String get currentSceneScopeId;
  bool get canDeleteCurrentScene;

  bool hasProjectWithId(String projectId);
  ProjectRecord? projectById(String projectId);
  SceneRecord? sceneById(String projectId, String sceneId);

  ProjectRecord createProject({String? projectName});
  void deleteProject(ProjectRecord project);
  Future<DeleteProjectResult> deleteProjectAndWait(ProjectRecord project);
  void selectProject(String projectId);
  void openProject(String projectId);
  void updateCurrentScene({
    required String sceneId,
    required String recentLocation,
  });
  List<ChapterOutlineMatch> matchOutlineCandidatesForTitle(String title);
  String? findSceneLocationConflict({
    required String sceneId,
    required String chapterLabel,
    required String volumeTitle,
  });
  String? findNewSceneLocationConflict({
    required String title,
    required String volumeTitle,
    bool associateOutline = true,
    String? outlineNodeId,
    bool reusePlaceholder = true,
  });
  List<String> get availableVolumeTitles;
  void createScene(
    String title, {
    String? volumeTitle,
    String? outlineNodeId,
    bool matchOutline = true,
    bool pinMatchedOutline = true,
    bool reusePlaceholder = true,
  });
  void renameCurrentScene(String title);
  void updateCurrentSceneChapterLabel(String chapterLabel);
  void updateCurrentSceneLocation({
    required String chapterLabel,
    required String volumeTitle,
  });
  void updateCurrentSceneSummary(String summary);
  void updateSceneWritingStatus({
    required String sceneId,
    required SceneWritingStatus status,
  });
  void moveCurrentSceneUp();
  void moveCurrentSceneDown();
  void deleteCurrentScene();
}

abstract interface class WorkspaceResourceLibraryFacade {
  List<CharacterRecord> get characters;
  List<WorldNodeRecord> get worldNodes;

  CharacterRecord createCharacter();
  void updateCharacter({
    required String characterId,
    String? name,
    String? role,
    String? note,
    String? need,
    String? summary,
    String? referenceSummary,
  });
  void setCharacterSceneLinked({
    required String characterId,
    required String sceneId,
    required bool linked,
  });
  void deleteCharacter(String characterId);
  void createWorldNode();
  void updateWorldNode({
    required String nodeId,
    String? title,
    String? location,
    String? type,
    String? detail,
    String? summary,
    String? ruleSummary,
    String? referenceSummary,
  });
  void setWorldNodeSceneLinked({
    required String nodeId,
    required String sceneId,
    required bool linked,
  });
  void deleteWorldNode(String nodeId);
}

abstract interface class WorkspaceStyleFacade {
  StyleInputMode get styleInputMode;
  int get styleIntensity;
  String get styleBindingFeedback;
  Map<String, Object?> get styleQuestionnaireDraft;
  String get styleJsonDraft;
  List<StyleProfileRecord> get styleProfiles;
  String get selectedStyleProfileId;
  StyleProfileRecord? get selectedStyleProfile;
  StyleWorkflowState get styleWorkflowState;
  String get styleWorkflowMessage;
  List<String> get styleWarningMessages;

  void setStyleInputMode(StyleInputMode mode);
  void updateStyleQuestionnaireField(String fieldId, Object? value);
  void toggleStyleQuestionnaireTag(String fieldId, String value);
  void setStyleJsonDraft(String value);
  void selectStyleProfile(String profileId);
  void saveCustomStyleProfile(
    StyleProfileRecord profile, {
    String? workflowMessage,
  });
  void generateStyleProfileFromQuestionnaire();
  void importStyleFromJsonDraft();
  void increaseStyleIntensity();
  void decreaseStyleIntensity();
  void bindStyleToProject();
  void bindStyleToScene();
}

abstract interface class WorkspaceAuditFacade {
  List<AuditIssueRecord> get auditIssues;
  int get selectedAuditIssueIndex;
  AuditIssueRecord? get selectedAuditIssueOrNull;
  AuditIssueRecord get selectedAuditIssue;
  AuditIssueFilter get auditIssueFilter;
  List<AuditIssueRecord> get filteredAuditIssues;
  String get auditActionFeedback;

  void selectAuditIssue(int index);
  void selectAuditIssueById(String issueId);
  void setAuditFilter(AuditIssueFilter filter);
  void updateSelectedAuditIgnoreReason(String value);
  void jumpToSelectedAuditScene();
  void markSelectedAuditIssueResolved();
  void ignoreSelectedAuditIssue();
}

import '../../../domain/workspace_models.dart';

enum FocusTier { standard, deep }

extension WorkbenchSceneWritingStatus on SceneWritingStatus {
  String get workbenchLabel => switch (this) {
    SceneWritingStatus.outline => '大纲',
    SceneWritingStatus.aiDraft => 'AI 初稿',
    SceneWritingStatus.drafting => '作者起草',
    SceneWritingStatus.revising => '精修中',
    SceneWritingStatus.completed => '已精校定稿',
  };

  bool get isStyleCalibrationEligible =>
      this == SceneWritingStatus.drafting ||
      this == SceneWritingStatus.revising ||
      this == SceneWritingStatus.completed;
}

enum WorkbenchUiState {
  defaultHidden,
  missingCharacterReference,
  missingWorldReference,
}

enum WorkbenchToolPanel {
  resources,
  ai,
  settings,
  revision,
  dialogue,
  subScenes,
  reference,
}

enum AiToolMode { rewrite, continueWriting }

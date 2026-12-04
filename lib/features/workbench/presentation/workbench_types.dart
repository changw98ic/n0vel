import '../../../domain/workspace_models.dart';

enum FocusTier { standard, deep }

extension WorkbenchSceneWritingStatus on SceneWritingStatus {
  String get workbenchLabel => switch (this) {
    SceneWritingStatus.outline => '大纲',
    SceneWritingStatus.drafting => '起草中',
    SceneWritingStatus.revising => '精修中',
    SceneWritingStatus.completed => '已完成',
  };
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
  reference,
}

enum AiToolMode { rewrite, continueWriting }

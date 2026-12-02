import 'package:flutter/material.dart';

import '../../../domain/workspace_models.dart';

enum WorkbenchView { writing, compare }

enum FocusTier { standard, deep }

class WorkbenchOverlayFlags {
  const WorkbenchOverlayFlags({
    this.dialogue = false,
    this.annotations = false,
    this.findings = false,
    this.searchHits = false,
  });

  final bool dialogue;
  final bool annotations;
  final bool findings;
  final bool searchHits;

  WorkbenchOverlayFlags copyWith({
    bool? dialogue,
    bool? annotations,
    bool? findings,
    bool? searchHits,
  }) => WorkbenchOverlayFlags(
    dialogue: dialogue ?? this.dialogue,
    annotations: annotations ?? this.annotations,
    findings: findings ?? this.findings,
    searchHits: searchHits ?? this.searchHits,
  );

  @override
  bool operator ==(Object other) =>
      other is WorkbenchOverlayFlags &&
      dialogue == other.dialogue &&
      annotations == other.annotations &&
      findings == other.findings &&
      searchHits == other.searchHits;

  @override
  int get hashCode => Object.hash(dialogue, annotations, findings, searchHits);
}

extension WorkbenchSceneWritingStatus on SceneWritingStatus {
  String get workbenchLabel => switch (this) {
    SceneWritingStatus.outline => '大纲',
    SceneWritingStatus.drafting => '起草中',
    SceneWritingStatus.revising => '精修中',
    SceneWritingStatus.completed => '已完成',
  };
}

const Color workbenchAccentColor = Color(0xFFB6813B);

enum WorkbenchUiState {
  defaultHidden,
  menuDrawerOpen,
  apiKeyMissing,
  missingCharacterBinding,
  missingCharacterReference,
  missingWorldReference,
  noSimulationYet,
  contextSynced,
  simulationCompleted,
  simulationFailedSummary,
}

enum WorkbenchToolPanel { resources, ai, settings }

enum AiToolMode { rewrite, continueWriting }

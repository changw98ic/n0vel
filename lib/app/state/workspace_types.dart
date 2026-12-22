import 'package:novel_writer/domain/workspace_models.dart';
export 'package:novel_writer/domain/workspace_models.dart';

// ============================================================================
// UI-only Enums
// ============================================================================

enum StyleInputMode { questionnaire, json }

enum StyleWorkflowState {
  ready,
  empty,
  jsonError,
  unsupportedVersion,
  unknownFieldsIgnored,
  missingRequiredFields,
  validationFailed,
  maxProfilesReached,
  sceneOverrideNotice,
}

enum AuditIssueFilter { all, open, resolved, ignored }

// ============================================================================
// UI State Classes
// ============================================================================

class ProjectStyleState {
  const ProjectStyleState({
    required this.inputMode,
    required this.intensity,
    required this.bindingFeedback,
    required this.questionnaireDraft,
    required this.jsonDraft,
    required this.profiles,
    required this.selectedProfileId,
    required this.workflowState,
    required this.workflowMessage,
    required this.warningMessages,
  });

  final StyleInputMode inputMode;
  final int intensity;
  final String bindingFeedback;
  final Map<String, Object?> questionnaireDraft;
  final String jsonDraft;
  final List<StyleProfileRecord> profiles;
  final String selectedProfileId;
  final StyleWorkflowState workflowState;
  final String workflowMessage;
  final List<String> warningMessages;

  Map<String, Object?> toJson() {
    return {
      'styleInputMode': inputMode.name,
      'styleIntensity': intensity,
      'styleBindingFeedback': bindingFeedback,
      'questionnaireDraft': questionnaireDraft,
      'styleJsonDraft': jsonDraft,
      'styleProfiles': [for (final profile in profiles) profile.toJson()],
      'selectedStyleProfileId': selectedProfileId,
      'styleWorkflowState': workflowState.name,
      'styleWorkflowMessage': workflowMessage,
      'styleWarningMessages': warningMessages,
    };
  }

  ProjectStyleState copyWith({
    StyleInputMode? inputMode,
    int? intensity,
    String? bindingFeedback,
    Map<String, Object?>? questionnaireDraft,
    String? jsonDraft,
    List<StyleProfileRecord>? profiles,
    String? selectedProfileId,
    StyleWorkflowState? workflowState,
    String? workflowMessage,
    List<String>? warningMessages,
  }) {
    return ProjectStyleState(
      inputMode: inputMode ?? this.inputMode,
      intensity: intensity ?? this.intensity,
      bindingFeedback: bindingFeedback ?? this.bindingFeedback,
      questionnaireDraft: questionnaireDraft ?? this.questionnaireDraft,
      jsonDraft: jsonDraft ?? this.jsonDraft,
      profiles: profiles ?? this.profiles,
      selectedProfileId: selectedProfileId ?? this.selectedProfileId,
      workflowState: workflowState ?? this.workflowState,
      workflowMessage: workflowMessage ?? this.workflowMessage,
      warningMessages: warningMessages ?? this.warningMessages,
    );
  }
}

class ProjectAuditUiState {
  const ProjectAuditUiState({
    required this.selectedIssueId,
    required this.selectedIssueIndex,
    required this.filter,
    required this.actionFeedback,
  });

  final String selectedIssueId;
  final int selectedIssueIndex;
  final AuditIssueFilter filter;
  final String actionFeedback;

  Map<String, Object?> toJson() {
    return {
      'selectedAuditIssueId': selectedIssueId,
      'selectedAuditIssueIndex': selectedIssueIndex,
      'auditFilter': filter.name,
      'auditActionFeedback': actionFeedback,
    };
  }

  ProjectAuditUiState copyWith({
    String? selectedIssueId,
    int? selectedIssueIndex,
    AuditIssueFilter? filter,
    String? actionFeedback,
  }) {
    return ProjectAuditUiState(
      selectedIssueId: selectedIssueId ?? this.selectedIssueId,
      selectedIssueIndex: selectedIssueIndex ?? this.selectedIssueIndex,
      filter: filter ?? this.filter,
      actionFeedback: actionFeedback ?? this.actionFeedback,
    );
  }
}

class WritingPositionRecord {
  const WritingPositionRecord({
    required this.caretOffset,
    required this.scrollOffset,
  });

  final int caretOffset;
  final double scrollOffset;

  Map<String, Object?> toJson() => {
    'caretOffset': caretOffset,
    'scrollOffset': scrollOffset,
  };

  static WritingPositionRecord? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final caretRaw = raw['caretOffset'];
    final scrollRaw = raw['scrollOffset'];
    final caret = caretRaw is num
        ? (caretRaw.isFinite ? caretRaw.toInt() : null)
        : int.tryParse(caretRaw?.toString() ?? '');
    final scroll = scrollRaw is num
        ? scrollRaw.toDouble()
        : double.tryParse(scrollRaw?.toString() ?? '');
    if (caret == null || scroll == null || caret < 0) return null;
    if (!scroll.isFinite || scroll < 0) return null;
    return WritingPositionRecord(caretOffset: caret, scrollOffset: scroll);
  }
}

class ProjectWorkbenchUiState {
  const ProjectWorkbenchUiState({
    this.writingPositions = const {},
    this.pinnedOutlineNodeIds = const {},
  });

  final Map<String, WritingPositionRecord> writingPositions;
  final Map<String, String> pinnedOutlineNodeIds;

  bool get isEmpty => writingPositions.isEmpty && pinnedOutlineNodeIds.isEmpty;

  Map<String, Object?> toJson() => {
    'writingPositions': {
      for (final entry in writingPositions.entries)
        entry.key: entry.value.toJson(),
    },
    'pinnedOutlineNodeIds': Map<String, String>.from(pinnedOutlineNodeIds),
  };

  static ProjectWorkbenchUiState fromJson(Object? raw) {
    if (raw is! Map) return const ProjectWorkbenchUiState();
    final positions = <String, WritingPositionRecord>{};
    final rawPositions = raw['writingPositions'];
    if (rawPositions is Map) {
      for (final entry in rawPositions.entries) {
        final sceneId = entry.key.toString().trim();
        if (sceneId.isEmpty) continue;
        final parsed = WritingPositionRecord.tryParse(entry.value);
        if (parsed != null) positions[sceneId] = parsed;
      }
    }
    final pinned = <String, String>{};
    final rawPinned = raw['pinnedOutlineNodeIds'];
    if (rawPinned is Map) {
      for (final entry in rawPinned.entries) {
        final sceneId = entry.key.toString().trim();
        final nodeId = entry.value?.toString().trim() ?? '';
        if (sceneId.isNotEmpty && nodeId.isNotEmpty) {
          pinned[sceneId] = nodeId;
        }
      }
    }
    return ProjectWorkbenchUiState(
      writingPositions: positions,
      pinnedOutlineNodeIds: pinned,
    );
  }

  ProjectWorkbenchUiState copyWith({
    Map<String, WritingPositionRecord>? writingPositions,
    Map<String, String>? pinnedOutlineNodeIds,
  }) {
    return ProjectWorkbenchUiState(
      writingPositions: writingPositions ?? this.writingPositions,
      pinnedOutlineNodeIds: pinnedOutlineNodeIds ?? this.pinnedOutlineNodeIds,
    );
  }
}

class StyleValidationResult {
  const StyleValidationResult({
    required this.state,
    required this.message,
    required this.warningMessages,
    required this.profileJson,
  });

  final StyleWorkflowState state;
  final String message;
  final List<String> warningMessages;
  final Map<String, Object?> profileJson;
}

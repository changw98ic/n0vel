import 'dart:math';

import 'package:novel_writer/app/state/app_project_scoped_store.dart';

import '../domain/dialogue_parser.dart';
import '../domain/review_anchor.dart';
import '../domain/review_anchor_relocator.dart';
import 'dialogue_speaker_storage.dart';

class DialogueSpeakerStore extends AppProjectScopedStore {
  DialogueSpeakerStore({
    DialogueSpeakerStorage? storage,
    super.workspaceStore,
    super.eventBus,
    super.fallbackProjectId,
  }) : _storage = storage ?? createDefaultDialogueSpeakerStorage() {
    _load();
  }

  final DialogueSpeakerStorage _storage;
  final _overrides = <String, DialogueSpeakerOverride>{};
  static final _random = Random.secure();

  List<DialogueSpeakerOverride> get overrides =>
      List.unmodifiable(_overrides.values);

  List<DialogueSpeakerOverride> overridesForScope(String sceneScopeId) =>
      List.unmodifiable(_storage.load(sceneScopeId));

  Future<DialogueSpeakerOverride> setManualSpeaker({
    required String speakerName,
    required String documentText,
    required int startOffset,
    required int endOffset,
  }) async {
    final name = speakerName.trim();
    if (name.isEmpty) {
      throw ArgumentError.value(
        speakerName,
        'speakerName',
        'Speaker name is empty',
      );
    }
    final sceneScopeId = activeProjectId;
    if (sceneScopeId.isEmpty) throw StateError('No active scene');
    final segment = const DialogueParser()
        .parse(documentText, manualOverrides: overrides)
        .firstWhere(
          (segment) =>
              segment.startOffset == startOffset &&
              segment.endOffset == endOffset,
          orElse: () => throw ArgumentError('Select a complete dialogue span'),
        );
    final id =
        segment.speakerOverrideId ??
        List.generate(
          16,
          (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
    final override = DialogueSpeakerOverride(
      id: id,
      sceneScopeId: sceneScopeId,
      speakerName: name,
      anchor: ReviewAnchor.fromSelection(
        id: id,
        sceneScopeId: sceneScopeId,
        documentText: documentText,
        startOffset: startOffset,
        endOffset: endOffset,
      ),
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final staleIds = <String>[];
    if (segment.speakerOverrideId != null && _overrides.length > 1) {
      final relocated = const ReviewAnchorRelocator().relocateAll([
        for (final old in _overrides.values)
          if (old.id != id) old.anchor,
      ], currentText: documentText);
      for (final result in relocated) {
        final anchor = result.anchor;
        if (anchor.effectiveStart == startOffset &&
            anchor.effectiveEnd == endOffset) {
          staleIds.add(anchor.id);
        }
      }
    }
    _storage.save(override);
    _overrides[id] = override;
    for (final staleId in staleIds) {
      _storage.remove(sceneScopeId, staleId);
      _overrides.remove(staleId);
    }
    notifyListeners();
    return override;
  }

  Future<DialogueSpeakerOverride?> setClassification({
    required DialogueClassification classification,
    required String documentText,
    required int startOffset,
    required int endOffset,
  }) async {
    final sceneScopeId = activeProjectId;
    if (sceneScopeId.isEmpty) throw StateError('No active scene');
    final segment = const DialogueParser()
        .parse(documentText, manualOverrides: overrides)
        .firstWhere(
          (segment) =>
              segment.startOffset == startOffset &&
              segment.endOffset == endOffset,
          orElse: () => throw ArgumentError('Select a complete dialogue span'),
        );
    final existingId = segment.speakerOverrideId;
    final existing = existingId == null ? null : _overrides[existingId];
    if (classification == DialogueClassification.spoken &&
        (existing == null || existing.speakerName.trim().isEmpty)) {
      if (existing != null) await clearManualSpeaker(existing.id);
      return null;
    }
    final id =
        existingId ??
        List.generate(
          16,
          (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
    final override = DialogueSpeakerOverride(
      id: id,
      sceneScopeId: sceneScopeId,
      speakerName: classification == DialogueClassification.spoken
          ? existing!.speakerName
          : '',
      anchor: ReviewAnchor.fromSelection(
        id: id,
        sceneScopeId: sceneScopeId,
        documentText: documentText,
        startOffset: startOffset,
        endOffset: endOffset,
      ),
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      classification: classification,
    );
    final staleIds = <String>[];
    if (existingId != null && _overrides.length > 1) {
      final relocated = const ReviewAnchorRelocator().relocateAll([
        for (final old in _overrides.values)
          if (old.id != id) old.anchor,
      ], currentText: documentText);
      for (final result in relocated) {
        final anchor = result.anchor;
        if (anchor.effectiveStart == startOffset &&
            anchor.effectiveEnd == endOffset) {
          staleIds.add(anchor.id);
        }
      }
    }
    _storage.save(override);
    _overrides[id] = override;
    for (final staleId in staleIds) {
      _storage.remove(sceneScopeId, staleId);
      _overrides.remove(staleId);
    }
    notifyListeners();
    return override;
  }

  Future<void> clearManualSpeaker(String id) async {
    _storage.remove(activeProjectId, id);
    if (_overrides.remove(id) != null) notifyListeners();
  }

  Future<DialogueSpeakerOverride> importOverride({
    required String sceneScopeId,
    required String documentText,
    required int startOffset,
    required int endOffset,
    required String speakerName,
    required DialogueClassification classification,
    required int updatedAtMs,
  }) async {
    if (sceneScopeId.isEmpty) throw StateError('No active scene');
    final name = speakerName.trim();
    if (classification == DialogueClassification.spoken && name.isEmpty) {
      throw ArgumentError.value(
        speakerName,
        'speakerName',
        'Speaker name is empty',
      );
    }
    final id = List.generate(
      16,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final override = DialogueSpeakerOverride(
      id: id,
      sceneScopeId: sceneScopeId,
      speakerName: classification == DialogueClassification.spoken ? name : '',
      anchor: ReviewAnchor.fromSelection(
        id: id,
        sceneScopeId: sceneScopeId,
        documentText: documentText,
        startOffset: startOffset,
        endOffset: endOffset,
      ),
      updatedAtMs: updatedAtMs,
      classification: classification,
    );
    _storage.save(override);
    if (activeProjectId == sceneScopeId) {
      _overrides[id] = override;
      notifyListeners();
    }
    return override;
  }

  void _load() {
    final sceneScopeId = activeProjectId;
    if (sceneScopeId.isEmpty) return;
    final restored = _storage.load(sceneScopeId);
    _overrides.clear();
    for (final override in restored) {
      _overrides[override.id] = override;
    }
  }

  @override
  void onProjectScopeChanged(String previousProjectId, String nextProjectId) {
    _overrides.clear();
  }

  @override
  Future<void> onRestore() async => _load();

  @override
  Future<void> clearDeletedProjectScope(String projectId) async {
    _storage.clearProject(projectId);
    if (activeProjectId.startsWith('$projectId::')) {
      _overrides.clear();
      notifyListeners();
    }
  }
}

import 'dart:math';

import 'package:novel_writer/app/state/app_project_scoped_store.dart';

import '../domain/chapter_sub_scene_models.dart';
import '../domain/review_anchor.dart';
import '../domain/review_anchor_relocator.dart';
import 'sub_scene_storage.dart';

class SubSceneStore extends AppProjectScopedStore {
  SubSceneStore({
    SubSceneStorage? storage,
    super.workspaceStore,
    super.eventBus,
    super.fallbackProjectId,
  }) : _storage = storage ?? createDefaultSubSceneStorage() {
    _load();
  }

  final SubSceneStorage _storage;
  final _subScenes = <String, ChapterSubScene>{};
  final _reviews = <String, SubSceneReviewEntry>{};
  static final _random = Random.secure();

  List<ChapterSubScene> get subScenes {
    final items = _subScenes.values.toList()
      ..sort((left, right) {
        final leftStart = left.start;
        final rightStart = right.start;
        if (leftStart != null && rightStart != null) {
          final order = leftStart.compareTo(rightStart);
          if (order != 0) return order;
        } else if (leftStart != null) {
          return -1;
        } else if (rightStart != null) {
          return 1;
        }
        final created = left.createdAtMs.compareTo(right.createdAtMs);
        return created != 0 ? created : left.id.compareTo(right.id);
      });
    return List.unmodifiable(items);
  }

  List<SubSceneReviewEntry> reviewsFor(String subSceneId) {
    final items =
        [
          for (final entry in _reviews.values)
            if (entry.subSceneId == subSceneId) entry,
        ]..sort((left, right) {
          final created = left.createdAtMs.compareTo(right.createdAtMs);
          return created != 0 ? created : left.id.compareTo(right.id);
        });
    return List.unmodifiable(items);
  }

  List<ChapterSubScene> subScenesForScope(String sceneScopeId) {
    final items = _storage.loadSubScenes(sceneScopeId)
      ..sort((left, right) {
        final leftStart = left.start;
        final rightStart = right.start;
        if (leftStart != null && rightStart != null) {
          final order = leftStart.compareTo(rightStart);
          if (order != 0) return order;
        } else if (leftStart != null) {
          return -1;
        } else if (rightStart != null) {
          return 1;
        }
        final created = left.createdAtMs.compareTo(right.createdAtMs);
        return created != 0 ? created : left.id.compareTo(right.id);
      });
    return List.unmodifiable(items);
  }

  List<SubSceneReviewEntry> reviewsForScope(String sceneScopeId) {
    final items = _storage.loadReviews(sceneScopeId)
      ..sort((left, right) {
        final created = left.createdAtMs.compareTo(right.createdAtMs);
        return created != 0 ? created : left.id.compareTo(right.id);
      });
    return List.unmodifiable(items);
  }

  Future<ChapterSubScene> addSubScene({
    required String title,
    required String documentText,
    required int startOffset,
    required int endOffset,
  }) async {
    final sceneScopeId = activeProjectId;
    if (sceneScopeId.isEmpty) throw StateError('No active scene');
    final trimmedTitle = _requireText(title, 'title');
    if (startOffset >= endOffset) {
      throw ArgumentError('Sub-scene selection is empty');
    }
    final id = _newId();
    final now = DateTime.now().millisecondsSinceEpoch;
    final subScene = ChapterSubScene(
      id: id,
      sceneScopeId: sceneScopeId,
      title: trimmedTitle,
      anchor: ReviewAnchor.fromSelection(
        id: id,
        sceneScopeId: sceneScopeId,
        documentText: documentText,
        startOffset: startOffset,
        endOffset: endOffset,
      ),
      createdAtMs: now,
      updatedAtMs: now,
    );
    _storage.upsertSubScene(subScene);
    _subScenes[id] = subScene;
    notifyListeners();
    return subScene;
  }

  Future<ChapterSubScene> updateSubSceneTitle({
    required String id,
    required String title,
  }) async {
    final current = _subScene(id);
    final trimmedTitle = _requireText(title, 'title');
    final updated = current.copyWith(
      title: trimmedTitle,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _storage.upsertSubScene(
      updated.copyWith(anchor: _sourceAnchor(current.anchor)),
    );
    _subScenes[id] = updated;
    notifyListeners();
    return updated;
  }

  Future<ChapterSubScene> manuallyRelocateSubScene({
    required String id,
    required String documentText,
    required int startOffset,
    required int endOffset,
  }) async {
    final current = _subScene(id);
    if (startOffset >= endOffset) {
      throw ArgumentError('Sub-scene selection is empty');
    }
    final updated = current.copyWith(
      anchor: ReviewAnchor.fromSelection(
        id: id,
        sceneScopeId: activeProjectId,
        documentText: documentText,
        startOffset: startOffset,
        endOffset: endOffset,
      ),
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _storage.upsertSubScene(updated);
    _subScenes[id] = updated;
    notifyListeners();
    return updated;
  }

  Future<void> removeSubScene(String id) async {
    final sceneScopeId = activeProjectId;
    final removed = _subScenes.remove(id);
    _storage.removeSubScene(sceneScopeId, id);
    _reviews.removeWhere((_, entry) => entry.subSceneId == id);
    if (removed != null) notifyListeners();
  }

  Future<SubSceneReviewEntry> addReviewEntry({
    required String subSceneId,
    required SubSceneReviewCategory category,
    required String reviewer,
    required String content,
  }) async {
    final sceneScopeId = activeProjectId;
    if (sceneScopeId.isEmpty) throw StateError('No active scene');
    _subScene(subSceneId);
    final trimmedReviewer = _requireText(reviewer, 'reviewer');
    final trimmedContent = _requireText(content, 'content');
    final id = _newId();
    final now = DateTime.now().millisecondsSinceEpoch;
    final entry = SubSceneReviewEntry(
      id: id,
      subSceneId: subSceneId,
      sceneScopeId: sceneScopeId,
      category: category,
      reviewer: trimmedReviewer,
      content: trimmedContent,
      createdAtMs: now,
      updatedAtMs: now,
    );
    _storage.upsertReview(entry);
    _reviews[id] = entry;
    notifyListeners();
    return entry;
  }

  Future<ChapterSubScene> importSubScene({
    required String sceneScopeId,
    required String title,
    required String documentText,
    required int startOffset,
    required int endOffset,
    required int createdAtMs,
    required int updatedAtMs,
  }) async {
    if (sceneScopeId.isEmpty) throw StateError('No active scene');
    final trimmedTitle = _requireText(title, 'title');
    if (startOffset >= endOffset) {
      throw ArgumentError('Sub-scene selection is empty');
    }
    final id = _newId();
    final subScene = ChapterSubScene(
      id: id,
      sceneScopeId: sceneScopeId,
      title: trimmedTitle,
      anchor: ReviewAnchor.fromSelection(
        id: id,
        sceneScopeId: sceneScopeId,
        documentText: documentText,
        startOffset: startOffset,
        endOffset: endOffset,
      ),
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs,
    );
    _storage.upsertSubScene(subScene);
    if (activeProjectId == sceneScopeId) {
      _subScenes[id] = subScene;
      notifyListeners();
    }
    return subScene;
  }

  Future<SubSceneReviewEntry> importReviewEntry({
    required String sceneScopeId,
    required String subSceneId,
    required SubSceneReviewCategory category,
    required String reviewer,
    required String content,
    required int createdAtMs,
    required int updatedAtMs,
  }) async {
    if (sceneScopeId.isEmpty) throw StateError('No active scene');
    final trimmedReviewer = _requireText(reviewer, 'reviewer');
    final trimmedContent = _requireText(content, 'content');
    final id = _newId();
    final entry = SubSceneReviewEntry(
      id: id,
      subSceneId: subSceneId,
      sceneScopeId: sceneScopeId,
      category: category,
      reviewer: trimmedReviewer,
      content: trimmedContent,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs,
    );
    _storage.upsertReview(entry);
    if (activeProjectId == sceneScopeId) {
      _reviews[id] = entry;
      notifyListeners();
    }
    return entry;
  }

  Future<SubSceneReviewEntry> updateReviewEntry({
    required String id,
    required SubSceneReviewCategory category,
    required String reviewer,
    required String content,
  }) async {
    final current = _review(id);
    final updated = current.copyWith(
      category: category,
      reviewer: _requireText(reviewer, 'reviewer'),
      content: _requireText(content, 'content'),
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _storage.upsertReview(updated);
    _reviews[id] = updated;
    notifyListeners();
    return updated;
  }

  Future<void> removeReviewEntry(String id) async {
    final sceneScopeId = activeProjectId;
    final removed = _reviews.remove(id);
    _storage.removeReview(sceneScopeId, id);
    if (removed != null) notifyListeners();
  }

  void relocateForText(String currentText) {
    if (_subScenes.isEmpty) return;
    final results = const ReviewAnchorRelocator().relocateAll([
      for (final subScene in _subScenes.values) subScene.anchor,
    ], currentText: currentText);
    var changed = false;
    for (final result in results) {
      final anchor = result.anchor;
      final subScene = _subScene(anchor.id);
      if (anchor != subScene.anchor) {
        _subScenes[anchor.id] = subScene.copyWith(anchor: anchor);
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  ChapterSubScene _subScene(String id) =>
      _subScenes[id] ?? (throw StateError('Sub-scene not found in scene: $id'));

  SubSceneReviewEntry _review(String id) =>
      _reviews[id] ??
      (throw StateError('Review entry not found in scene: $id'));

  static String _requireText(String value, String name) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(value, name, 'Text is empty');
    }
    return trimmed;
  }

  static ReviewAnchor _sourceAnchor(ReviewAnchor anchor) => anchor.copyWith(
    matchState: AnchorMatchState.exact,
    lastResolvedStart: null,
    lastResolvedEnd: null,
    resolvedQuotedText: null,
  );

  String _newId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  void _load() {
    final sceneScopeId = activeProjectId;
    _subScenes.clear();
    _reviews.clear();
    if (sceneScopeId.isEmpty) return;
    for (final subScene in _storage.loadSubScenes(sceneScopeId)) {
      _subScenes[subScene.id] = subScene;
    }
    for (final entry in _storage.loadReviews(sceneScopeId)) {
      _reviews[entry.id] = entry;
    }
  }

  @override
  void onProjectScopeChanged(String previousProjectId, String nextProjectId) {
    _subScenes.clear();
    _reviews.clear();
  }

  @override
  Future<void> onRestore() async => _load();

  @override
  Future<void> clearDeletedProjectScope(String projectId) async {
    _storage.clearProject(projectId);
    if (activeProjectId.startsWith('$projectId::')) {
      _subScenes.clear();
      _reviews.clear();
      notifyListeners();
    }
  }
}

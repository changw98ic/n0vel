import '../domain/chapter_sub_scene_models.dart';
import 'sub_scene_storage_stub.dart'
    if (dart.library.io) 'sub_scene_storage_io.dart';

abstract interface class SubSceneStorage {
  List<ChapterSubScene> loadSubScenes(String sceneScopeId);
  List<SubSceneReviewEntry> loadReviews(String sceneScopeId);
  void upsertSubScene(ChapterSubScene subScene);
  void removeSubScene(String sceneScopeId, String id);
  void upsertReview(SubSceneReviewEntry entry);
  void removeReview(String sceneScopeId, String id);
  void clearProject(String projectId);
}

class InMemorySubSceneStorage implements SubSceneStorage {
  final _subScenes = <String, ChapterSubScene>{};
  final _reviews = <String, SubSceneReviewEntry>{};

  @override
  List<ChapterSubScene> loadSubScenes(String sceneScopeId) => [
    for (final item in _subScenes.values)
      if (item.sceneScopeId == sceneScopeId) item,
  ];

  @override
  List<SubSceneReviewEntry> loadReviews(String sceneScopeId) => [
    for (final item in _reviews.values)
      if (item.sceneScopeId == sceneScopeId) item,
  ];

  @override
  void upsertSubScene(ChapterSubScene subScene) {
    final existing = _subScenes[subScene.id];
    if (existing != null && existing.sceneScopeId != subScene.sceneScopeId) {
      throw StateError('Sub-scene belongs to another scene: ${subScene.id}');
    }
    _subScenes[subScene.id] = subScene;
  }

  @override
  void removeSubScene(String sceneScopeId, String id) {
    if (_subScenes[id]?.sceneScopeId != sceneScopeId) return;
    _subScenes.remove(id);
    _reviews.removeWhere(
      (_, entry) =>
          entry.sceneScopeId == sceneScopeId && entry.subSceneId == id,
    );
  }

  @override
  void upsertReview(SubSceneReviewEntry entry) {
    final existing = _reviews[entry.id];
    if (existing != null && existing.sceneScopeId != entry.sceneScopeId) {
      throw StateError('Review entry belongs to another scene: ${entry.id}');
    }
    _reviews[entry.id] = entry;
  }

  @override
  void removeReview(String sceneScopeId, String id) {
    if (_reviews[id]?.sceneScopeId == sceneScopeId) _reviews.remove(id);
  }

  @override
  void clearProject(String projectId) {
    _subScenes.removeWhere(
      (_, item) => item.sceneScopeId.startsWith('$projectId::'),
    );
    _reviews.removeWhere(
      (_, item) => item.sceneScopeId.startsWith('$projectId::'),
    );
  }
}

SubSceneStorage createDefaultSubSceneStorage() => createSubSceneStorage();

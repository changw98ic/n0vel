import '../domain/quick_mark_models.dart';
import 'quick_mark_storage_stub.dart'
    if (dart.library.io) 'quick_mark_storage_io.dart';

abstract interface class QuickMarkStorage {
  List<QuickMarkAnnotation> load(String sceneScopeId);
  void insert(QuickMarkAnnotation annotation);
  void update(QuickMarkAnnotation annotation);
  void remove(String sceneScopeId, String id);
  void clearProject(String projectId);
}

class InMemoryQuickMarkStorage implements QuickMarkStorage {
  final _annotations = <String, QuickMarkAnnotation>{};

  @override
  List<QuickMarkAnnotation> load(String sceneScopeId) => [
    for (final annotation in _annotations.values)
      if (annotation.sceneScopeId == sceneScopeId) annotation,
  ];

  @override
  void insert(QuickMarkAnnotation annotation) {
    if (_annotations.containsKey(annotation.id)) {
      throw StateError('Duplicate annotation: ${annotation.id}');
    }
    _annotations[annotation.id] = annotation;
  }

  @override
  void update(QuickMarkAnnotation annotation) {
    if (_annotations[annotation.id]?.sceneScopeId != annotation.sceneScopeId) {
      throw StateError('Annotation not found in scene: ${annotation.id}');
    }
    _annotations[annotation.id] = annotation;
  }

  @override
  void remove(String sceneScopeId, String id) {
    if (_annotations[id]?.sceneScopeId == sceneScopeId) _annotations.remove(id);
  }

  @override
  void clearProject(String projectId) => _annotations.removeWhere(
    (_, annotation) => annotation.sceneScopeId.startsWith('$projectId::'),
  );
}

QuickMarkStorage createDefaultQuickMarkStorage() => createQuickMarkStorage();

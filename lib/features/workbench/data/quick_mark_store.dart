import 'dart:math';

import 'package:novel_writer/app/state/app_project_scoped_store.dart';

import '../domain/quick_mark_models.dart';
import '../domain/review_anchor.dart';
import '../domain/review_anchor_relocator.dart';
import 'quick_mark_storage.dart';

class QuickMarkStore extends AppProjectScopedStore {
  QuickMarkStore({
    QuickMarkStorage? storage,
    super.workspaceStore,
    super.eventBus,
    super.fallbackProjectId,
  }) : _storage = storage ?? createDefaultQuickMarkStorage() {
    _load();
  }

  final QuickMarkStorage _storage;
  final _annotations = <String, QuickMarkAnnotation>{};
  static final _random = Random.secure();

  List<QuickMarkAnnotation> get annotations =>
      List.unmodifiable(_annotations.values);

  List<QuickMarkAnnotation> get openAnnotations => [
    for (final annotation in _annotations.values)
      if (annotation.status == QuickMarkStatus.open) annotation,
  ];

  List<QuickMarkAnnotation> annotationsForScene(String sceneScopeId) {
    if (sceneScopeId.isEmpty) return const [];
    if (sceneScopeId == activeProjectId) return annotations;
    return List.unmodifiable(_storage.load(sceneScopeId));
  }

  Future<QuickMarkAnnotation> importAnnotation({
    required String sceneScopeId,
    required QuickMarkCategory category,
    required String note,
    required QuickMarkStatus status,
    required String documentText,
    required int startOffset,
    required int endOffset,
    required int createdAtMs,
    required int updatedAtMs,
    ReviewAnchor Function(String id, String sceneScopeId)? anchorBuilder,
  }) async {
    if (sceneScopeId.isEmpty) throw StateError('No active scene');
    final id = _newAnnotationId();
    final annotation = QuickMarkAnnotation(
      id: id,
      sceneScopeId: sceneScopeId,
      category: category,
      note: note,
      status: status,
      anchor:
          anchorBuilder?.call(id, sceneScopeId) ??
          ReviewAnchor.fromSelection(
            id: id,
            sceneScopeId: sceneScopeId,
            documentText: documentText,
            startOffset: startOffset,
            endOffset: endOffset,
          ),
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs,
    );
    _storage.insert(annotation);
    if (sceneScopeId == activeProjectId) {
      _annotations[id] = annotation;
      notifyListeners();
    }
    return annotation;
  }

  List<QuickMarkAnnotation> annotationsByCategory(QuickMarkCategory category) =>
      [
        for (final annotation in _annotations.values)
          if (annotation.category == category) annotation,
      ];

  Future<QuickMarkAnnotation> addAnnotation({
    required QuickMarkCategory category,
    required String documentText,
    required int startOffset,
    required int endOffset,
    String note = '',
  }) async {
    final sceneScopeId = activeProjectId;
    if (sceneScopeId.isEmpty) throw StateError('No active scene');
    final id = _newAnnotationId();
    final now = DateTime.now().millisecondsSinceEpoch;
    final annotation = QuickMarkAnnotation(
      id: id,
      sceneScopeId: sceneScopeId,
      category: category,
      note: note,
      status: QuickMarkStatus.open,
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
    _storage.insert(annotation);
    _annotations[id] = annotation;
    notifyListeners();
    return annotation;
  }

  Future<QuickMarkAnnotation> updateAnnotation({
    required String id,
    QuickMarkCategory? category,
    String? note,
    QuickMarkStatus? status,
    ReviewAnchor? anchor,
  }) async {
    final annotation = _annotation(id).copyWith(
      category: category,
      note: note,
      status: status,
      anchor: anchor,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final preserveAnchor =
        anchor != null ||
        annotation.anchor.finalQuotedText != null ||
        annotation.anchor.historicalOnly;
    final persistedAnchor = preserveAnchor
        ? annotation.anchor
        : annotation.anchor.copyWith(
            matchState: AnchorMatchState.exact,
            lastResolvedStart: null,
            lastResolvedEnd: null,
            resolvedQuotedText: null,
          );
    _storage.update(annotation.copyWith(anchor: persistedAnchor));
    _annotations[id] = annotation;
    notifyListeners();
    return annotation;
  }

  Future<void> removeAnnotation(String id) async {
    _storage.remove(activeProjectId, id);
    if (_annotations.remove(id) != null) notifyListeners();
  }

  void relocateForText(String currentText) {
    final results = const ReviewAnchorRelocator().relocateAll([
      for (final annotation in _annotations.values) annotation.anchor,
    ], currentText: currentText);
    var changed = false;
    for (final result in results) {
      final anchor = result.anchor;
      final annotation = _annotation(anchor.id);
      if (anchor != annotation.anchor) {
        _annotations[anchor.id] = annotation.copyWith(anchor: anchor);
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  Future<QuickMarkAnnotation> manuallyRelocate({
    required String id,
    required String documentText,
    required int startOffset,
    required int endOffset,
  }) async {
    final annotation = _annotation(id).copyWith(
      anchor: ReviewAnchor.fromSelection(
        id: id,
        sceneScopeId: activeProjectId,
        documentText: documentText,
        startOffset: startOffset,
        endOffset: endOffset,
      ),
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _storage.update(annotation);
    _annotations[id] = annotation;
    notifyListeners();
    return annotation;
  }

  String _newAnnotationId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  QuickMarkAnnotation _annotation(String id) =>
      _annotations[id] ??
      (throw StateError('Annotation not found in scene: $id'));

  void _load() {
    final sceneScopeId = activeProjectId;
    if (sceneScopeId.isEmpty) return;
    final restored = _storage.load(sceneScopeId);
    _annotations.clear();
    for (final annotation in restored) {
      _annotations[annotation.id] = annotation;
    }
  }

  @override
  void onProjectScopeChanged(String previousProjectId, String nextProjectId) {
    _annotations.clear();
  }

  @override
  Future<void> onRestore() async => _load();

  @override
  Future<void> clearDeletedProjectScope(String projectId) async {
    _storage.clearProject(projectId);
    if (activeProjectId.startsWith('$projectId::')) {
      _annotations.clear();
      notifyListeners();
    }
  }
}

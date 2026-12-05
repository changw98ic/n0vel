import 'package:novel_writer/app/state/app_project_scoped_store.dart';

import '../domain/chapter_quality_report_models.dart';
import 'chapter_quality_report_storage.dart';

final class ChapterQualityReportStore extends AppProjectScopedStore {
  ChapterQualityReportStore({
    ChapterQualityReportStorage? storage,
    super.workspaceStore,
    super.eventBus,
    super.fallbackProjectId,
  }) : _storage = storage ?? createDefaultChapterQualityReportStorage() {
    _load();
  }

  final ChapterQualityReportStorage _storage;
  List<ChapterQualityReportRecord> _reports = const [];
  final Map<String, int> _streamingCharsByScope = {};

  List<ChapterQualityReportRecord> get reports => _reports;
  ChapterQualityReportRecord? get latestReport => _reports.firstOrNull;
  int get streamingCharCount => _streamingCharsByScope[activeProjectId] ?? 0;

  void updateStreamingProgress(String sceneScopeId, int charCount) {
    final previous = _streamingCharsByScope[sceneScopeId] ?? 0;
    if (previous == charCount) return;
    if (charCount <= 0) {
      _streamingCharsByScope.remove(sceneScopeId);
    } else {
      _streamingCharsByScope[sceneScopeId] = charCount;
    }
    if (sceneScopeId == activeProjectId) {
      notifyListeners();
    }
  }

  Iterable<ChapterQualityReportRecord> get _scoredReports =>
      _reports.where((report) => report.layeredResult != null);

  ChapterQualityReportRecord? get latestReadyReport =>
      _scoredReports.firstOrNull;
  ChapterQualityReportRecord? get previousReadyReport =>
      _scoredReports.skip(1).firstOrNull;

  ChapterQualityComparison? get comparison {
    final reports = _scoredReports.take(2).toList();
    return reports.length < 2
        ? null
        : ChapterQualityComparison(previous: reports[1], current: reports[0]);
  }

  ChapterQualityReportRecord? findByDedupKey(
    String sceneScopeId,
    String contentHash,
    String evaluatorVersion,
  ) => _storage.findByDedupKey(sceneScopeId, contentHash, evaluatorVersion);

  bool upsertReport(
    ChapterQualityReportRecord report, {
    bool requireExisting = false,
  }) {
    final saved = _storage.save(report, requireExisting: requireExisting);
    if (saved && report.sceneScopeId == activeProjectId) _reload();
    return saved;
  }

  void removeReport(String sceneScopeId, String id) {
    _storage.deleteById(sceneScopeId, id);
    if (sceneScopeId == activeProjectId) _reload();
  }

  void markStaleIfContentChanged(
    String currentContentHash, {
    String? sceneScopeId,
  }) {
    final scope = sceneScopeId ?? activeProjectId;
    if (scope.isEmpty) return;
    if (_storage.markStaleForScene(scope, currentContentHash) &&
        scope == activeProjectId) {
      _reload();
    }
  }

  void _load() {
    _reports = activeProjectId.isEmpty
        ? const []
        : List.unmodifiable(_storage.loadForScene(activeProjectId));
  }

  void _reload() {
    _load();
    notifyListeners();
  }

  @override
  void onProjectScopeChanged(String previousProjectId, String nextProjectId) {
    _reports = const [];
  }

  @override
  Future<void> onRestore() async => _load();

  @override
  Future<void> clearDeletedProjectScope(String projectId) async {
    _storage.clearProject(projectId);
    if (activeProjectId.startsWith('$projectId::')) _reload();
  }
}

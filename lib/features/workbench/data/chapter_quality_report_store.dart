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

  List<ChapterQualityReportRecord> get reports => _reports;
  ChapterQualityReportRecord? get latestReport => _reports.firstOrNull;

  ChapterQualityReportRecord? get previousReadyReport => _reports
      .skip(1)
      .where((report) => report.layeredResult != null)
      .firstOrNull;

  ChapterQualityComparison? get comparison {
    final current = latestReport;
    final previous = previousReadyReport;
    return current?.layeredResult == null || previous == null
        ? null
        : ChapterQualityComparison(previous: previous, current: current!);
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
  Future<void> onRestore() async => _reload();

  @override
  Future<void> clearDeletedProjectScope(String projectId) async {
    _storage.clearProject(projectId);
    if (activeProjectId.startsWith('$projectId::')) _reload();
  }
}

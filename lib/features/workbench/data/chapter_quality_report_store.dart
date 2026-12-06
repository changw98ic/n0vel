import 'package:novel_writer/app/state/app_project_scoped_store.dart';

import '../domain/chapter_quality_report_models.dart';
import '../domain/publishing_platform_rubric.dart';
import 'chapter_quality_report_storage.dart';

final class ChapterQualityReportStore extends AppProjectScopedStore {
  ChapterQualityReportStore({
    ChapterQualityReportStorage? storage,
    super.workspaceStore,
    super.eventBus,
    super.fallbackProjectId,
  }) : _storage = storage ?? createDefaultChapterQualityReportStorage() {
    _storage.recoverInterruptedReports();
    _load();
  }

  final ChapterQualityReportStorage _storage;
  List<ChapterQualityReportRecord> _reports = const [];
  final _unsavedFailures = <String, ChapterQualityReportRecord>{};
  final Map<(String, PublishingPlatformTrack), int> _streamingCharsByKey = {};

  List<ChapterQualityReportRecord> get reports => _reports;
  ChapterQualityReportRecord? get latestReport => _reports.firstOrNull;
  int get streamingCharCount =>
      streamingCharCountForTrack(PublishingPlatformTrack.qidian);

  int streamingCharCountForTrack(PublishingPlatformTrack track) =>
      _streamingCharsByKey[(activeProjectId, track)] ?? 0;

  void updateStreamingProgress(
    String sceneScopeId,
    int charCount, {
    PublishingPlatformTrack platformTrack = PublishingPlatformTrack.qidian,
  }) {
    final key = (sceneScopeId, platformTrack);
    final previous = _streamingCharsByKey[key] ?? 0;
    if (previous == charCount) return;
    if (charCount <= 0) {
      _streamingCharsByKey.remove(key);
    } else {
      _streamingCharsByKey[key] = charCount;
    }
    if (sceneScopeId == activeProjectId) {
      notifyListeners();
    }
  }

  Iterable<ChapterQualityReportRecord> _reportsForTrack(
    PublishingPlatformTrack track,
  ) => _reports.where(
    (report) =>
        report.platformTrack == track ||
        (track == PublishingPlatformTrack.qidian &&
            report.platformTrack == null),
  );

  ChapterQualityReportRecord? latestReportForTrack(
    PublishingPlatformTrack track,
  ) => _reportsForTrack(track).firstOrNull;

  ChapterQualityReportRecord? latestReadyReportForTrack(
    PublishingPlatformTrack track,
  ) => _reportsForTrack(
    track,
  ).where((report) => report.layeredResult != null).firstOrNull;

  ChapterQualityComparison? comparisonForTrack(PublishingPlatformTrack track) {
    final scored = _reportsForTrack(
      track,
    ).where((report) => report.layeredResult != null).toList();
    if (scored.length < 2) return null;
    final current = scored.first;
    final previous = scored
        .skip(1)
        .where((report) => report.evaluatorVersion == current.evaluatorVersion)
        .firstOrNull;
    return previous == null
        ? null
        : ChapterQualityComparison(previous: previous, current: current);
  }

  Iterable<ChapterQualityReportRecord> get _scoredReports =>
      _reports.where((report) => report.layeredResult != null);

  ChapterQualityReportRecord? get latestReadyReport =>
      _scoredReports.firstOrNull;
  ChapterQualityReportRecord? get previousReadyReport {
    final current = latestReadyReport;
    if (current == null) return null;
    return _scoredReports
        .skip(1)
        .where((report) => report.evaluatorVersion == current.evaluatorVersion)
        .firstOrNull;
  }

  ChapterQualityComparison? get comparison {
    final current = latestReadyReport;
    final previous = previousReadyReport;
    if (current == null || previous == null) return null;
    return ChapterQualityComparison(previous: previous, current: current);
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
    if (saved) {
      _unsavedFailures.remove(report.id);
      if (report.sceneScopeId == activeProjectId) _reload();
    }
    return saved;
  }

  void publishUnsavedFailure(ChapterQualityReportRecord report) {
    _unsavedFailures[report.id] = report;
    if (report.sceneScopeId == activeProjectId) {
      _reports = _withUnsavedFailures(_reports);
      notifyListeners();
    }
  }

  void removeReport(String sceneScopeId, String id) {
    _storage.deleteById(sceneScopeId, id);
    _unsavedFailures.remove(id);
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
        : _withUnsavedFailures(_storage.loadForScene(activeProjectId));
  }

  List<ChapterQualityReportRecord> _withUnsavedFailures(
    List<ChapterQualityReportRecord> reports,
  ) => List.unmodifiable(
    reports.map((report) => _unsavedFailures[report.id] ?? report),
  );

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
    _unsavedFailures.removeWhere((_, report) => report.projectId == projectId);
    if (activeProjectId.startsWith('$projectId::')) _reload();
  }
}

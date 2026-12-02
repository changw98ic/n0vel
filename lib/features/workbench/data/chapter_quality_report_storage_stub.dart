import '../domain/chapter_quality_report_models.dart';
import 'chapter_quality_report_storage.dart';

final class InMemoryChapterQualityReportStorage
    implements ChapterQualityReportStorage {
  final _reports = <String, ChapterQualityReportRecord>{};

  @override
  bool save(ChapterQualityReportRecord report, {bool requireExisting = false}) {
    if (requireExisting && !_reports.containsKey(report.id)) return false;
    _reports.remove(report.id);
    _reports[report.id] = report;
    return true;
  }

  @override
  List<ChapterQualityReportRecord> loadForScene(String sceneScopeId) {
    final reports = [
      for (final report in _reports.values)
        if (report.sceneScopeId == sceneScopeId) report,
    ];
    final insertionOrder = {
      for (final (index, report) in reports.indexed) report.id: index,
    };
    return reports..sort((a, b) {
      final byTime = b.evaluatedAtMs.compareTo(a.evaluatedAtMs);
      return byTime == 0
          ? insertionOrder[b.id]!.compareTo(insertionOrder[a.id]!)
          : byTime;
    });
  }

  @override
  ChapterQualityReportRecord? findByDedupKey(
    String sceneScopeId,
    String contentHash,
    String evaluatorVersion,
  ) {
    final matches = loadForScene(sceneScopeId).where(
      (report) =>
          report.contentHash == contentHash &&
          report.evaluatorVersion == evaluatorVersion,
    );
    return matches
            .where((report) => report.status == QualityReportStatus.ready)
            .firstOrNull ??
        matches.firstOrNull;
  }

  @override
  bool markStaleForScene(String sceneScopeId, String currentContentHash) {
    var changed = false;
    _reports.updateAll((_, report) {
      if (report.sceneScopeId != sceneScopeId ||
          report.contentHash == currentContentHash ||
          (report.status != QualityReportStatus.ready &&
              report.status != QualityReportStatus.queued)) {
        return report;
      }
      changed = true;
      return report.copyWith(status: QualityReportStatus.stale);
    });
    return changed;
  }

  @override
  void clearProject(String projectId) =>
      _reports.removeWhere((_, report) => report.projectId == projectId);
}

ChapterQualityReportStorage createChapterQualityReportStorage() =>
    InMemoryChapterQualityReportStorage();

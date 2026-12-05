import '../domain/chapter_quality_report_models.dart';
import 'chapter_quality_report_storage.dart';

final class InMemoryChapterQualityReportStorage
    implements ChapterQualityReportStorage {
  final _reports = <String, ChapterQualityReportRecord>{};

  @override
  bool save(ChapterQualityReportRecord report, {bool requireExisting = false}) {
    if (requireExisting && !_reports.containsKey(report.id)) return false;
    _reports[report.id] = report;
    return true;
  }

  @override
  List<ChapterQualityReportRecord> loadForScene(String sceneScopeId) {
    final reports = [
      for (final report in _reports.values)
        if (report.sceneScopeId == sceneScopeId) report,
    ];
    return reports..sort((a, b) {
      final byTime = b.evaluatedAtMs.compareTo(a.evaluatedAtMs);
      return byTime == 0 ? b.id.compareTo(a.id) : byTime;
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
      if (report.sceneScopeId != sceneScopeId) return report;
      if (report.contentHash != currentContentHash &&
          report.status == QualityReportStatus.ready) {
        changed = true;
        return report.copyWith(status: QualityReportStatus.stale);
      }
      if (report.contentHash == currentContentHash &&
          report.status == QualityReportStatus.stale &&
          report.layeredResult != null) {
        changed = true;
        return report.copyWith(status: QualityReportStatus.ready);
      }
      return report;
    });
    return changed;
  }

  @override
  bool recoverInterruptedReports({String reason = '上次评分在应用退出时中断，请重新评分'}) {
    var changed = false;
    _reports.updateAll((_, report) {
      if (report.status != QualityReportStatus.queued &&
          report.status != QualityReportStatus.running) {
        return report;
      }
      changed = true;
      return report.copyWith(
        status: QualityReportStatus.failed,
        errorSummary: reason,
      );
    });
    return changed;
  }

  @override
  void deleteById(String sceneScopeId, String id) {
    if (_reports[id]?.sceneScopeId == sceneScopeId) _reports.remove(id);
  }

  @override
  void clearProject(String projectId) =>
      _reports.removeWhere((_, report) => report.projectId == projectId);
}

ChapterQualityReportStorage createChapterQualityReportStorage() =>
    InMemoryChapterQualityReportStorage();

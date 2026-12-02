import '../domain/chapter_quality_report_models.dart';
import 'chapter_quality_report_storage_stub.dart'
    if (dart.library.io) 'chapter_quality_report_storage_io.dart';

abstract interface class ChapterQualityReportStorage {
  bool save(ChapterQualityReportRecord report, {bool requireExisting = false});
  List<ChapterQualityReportRecord> loadForScene(String sceneScopeId);
  ChapterQualityReportRecord? findByDedupKey(
    String sceneScopeId,
    String contentHash,
    String evaluatorVersion,
  );
  bool markStaleForScene(String sceneScopeId, String currentContentHash);
  void deleteById(String sceneScopeId, String id);
  void clearProject(String projectId);
}

ChapterQualityReportStorage createDefaultChapterQualityReportStorage() =>
    createChapterQualityReportStorage();

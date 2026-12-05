import 'dart:convert';

import 'package:novel_writer/app/state/app_authoring_storage_io_support.dart';

import '../domain/chapter_quality_report_models.dart';
import 'chapter_quality_report_storage.dart';

final class SqliteChapterQualityReportStorage
    implements ChapterQualityReportStorage {
  SqliteChapterQualityReportStorage({String? dbPath})
    : _dbPath = dbPath ?? resolveAuthoringDbPath();

  final String _dbPath;

  @override
  bool save(
    ChapterQualityReportRecord report, {
    bool requireExisting = false,
  }) => withAuthoringDb(_dbPath, (db) {
    db.execute(
      '''
      INSERT OR REPLACE INTO workbench_quality_reports (
        id, project_id, scene_scope_id, chapter_key, content_hash,
        evaluator_version, status, overall_score, layered_result_json,
        token_usage_json, error_summary, evaluated_at_ms
      ) SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?
        WHERE NOT ? OR EXISTS (
          SELECT 1 FROM workbench_quality_reports WHERE id = ?
        )
      ''',
      [
        report.id,
        report.projectId,
        report.sceneScopeId,
        report.chapterKey,
        report.contentHash,
        report.evaluatorVersion,
        report.status.name,
        report.overallScore,
        if (report.layeredResult case final result?)
          jsonEncode(result.toJson())
        else
          null,
        if (report.tokenUsage case final usage?)
          jsonEncode(usage.toJson())
        else
          null,
        report.errorSummary,
        report.evaluatedAtMs,
        requireExisting ? 1 : 0,
        report.id,
      ],
    );
    return db.updatedRows != 0;
  });

  @override
  List<ChapterQualityReportRecord> loadForScene(String sceneScopeId) =>
      withAuthoringDb(_dbPath, (db) {
        final rows = db.select(
          '''
          SELECT * FROM workbench_quality_reports
          WHERE scene_scope_id = ?
          ORDER BY evaluated_at_ms DESC, id DESC
          ''',
          [sceneScopeId],
        );
        return rows.map(_readReport).toList();
      });

  @override
  ChapterQualityReportRecord? findByDedupKey(
    String sceneScopeId,
    String contentHash,
    String evaluatorVersion,
  ) => withAuthoringDb(_dbPath, (db) {
    final rows = db.select(
      '''
      SELECT * FROM workbench_quality_reports
      WHERE scene_scope_id = ? AND content_hash = ? AND evaluator_version = ?
      ORDER BY (status = 'ready') DESC, evaluated_at_ms DESC, id DESC
      LIMIT 1
      ''',
      [sceneScopeId, contentHash, evaluatorVersion],
    );
    return rows.isEmpty ? null : _readReport(rows.single);
  });

  @override
  bool markStaleForScene(String sceneScopeId, String currentContentHash) =>
      withAuthoringDb(_dbPath, (db) {
        db.execute(
          '''
          UPDATE workbench_quality_reports
          SET status = CASE status WHEN 'ready' THEN 'stale' ELSE 'ready' END
          WHERE scene_scope_id = ? AND (
            (content_hash <> ? AND status = 'ready') OR
            (content_hash = ? AND status = 'stale' AND layered_result_json IS NOT NULL)
          )
          ''',
          [sceneScopeId, currentContentHash, currentContentHash],
        );
        return db.updatedRows != 0;
      });

  @override
  bool recoverInterruptedReports({String reason = '上次评分在应用退出时中断，请重新评分'}) =>
      withAuthoringDb(_dbPath, (db) {
        db.execute(
          '''
      UPDATE workbench_quality_reports
      SET status = 'failed', error_summary = ?
      WHERE status IN ('queued', 'running')
      ''',
          [reason],
        );
        return db.updatedRows != 0;
      });

  @override
  void deleteById(String sceneScopeId, String id) => withAuthoringDb(
    _dbPath,
    (db) => db.execute(
      'DELETE FROM workbench_quality_reports WHERE scene_scope_id = ? AND id = ?',
      [sceneScopeId, id],
    ),
  );

  @override
  void clearProject(String projectId) => withAuthoringDb(
    _dbPath,
    (db) => db.execute(
      'DELETE FROM workbench_quality_reports WHERE project_id = ?',
      [projectId],
    ),
  );

  ChapterQualityReportRecord _readReport(Map<String, Object?> row) =>
      ChapterQualityReportRecord.fromJson({
        'id': row['id'],
        'projectId': row['project_id'],
        'sceneScopeId': row['scene_scope_id'],
        'chapterKey': row['chapter_key'],
        'contentHash': row['content_hash'],
        'evaluatorVersion': row['evaluator_version'],
        'status': row['status'],
        'overallScore': row['overall_score'],
        'layeredResult': _decodeJson(row['layered_result_json'] as String?),
        'tokenUsage': _decodeJson(row['token_usage_json'] as String?),
        'errorSummary': row['error_summary'],
        'evaluatedAtMs': row['evaluated_at_ms'],
      });

  Object? _decodeJson(String? value) =>
      value == null ? null : jsonDecode(value);
}

ChapterQualityReportStorage createChapterQualityReportStorage() =>
    SqliteChapterQualityReportStorage();

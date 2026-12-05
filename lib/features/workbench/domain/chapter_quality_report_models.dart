import '../../story_generation/domain/literary_quality_models.dart';
import 'publishing_platform_rubric.dart';

enum QualityReportStatus { queued, running, ready, stale, failed }

final class ChapterQualityTokenUsage {
  const ChapterQualityTokenUsage({
    required this.promptTokens,
    required this.completionTokens,
    required this.totalTokens,
    required this.providerModel,
  });

  final int? promptTokens;
  final int? completionTokens;
  final int? totalTokens;
  final String providerModel;

  Map<String, Object?> toJson() => {
    'promptTokens': promptTokens,
    'completionTokens': completionTokens,
    'totalTokens': totalTokens,
    'providerModel': providerModel,
  };

  factory ChapterQualityTokenUsage.fromJson(Map<String, Object?> json) =>
      ChapterQualityTokenUsage(
        promptTokens: json['promptTokens'] as int?,
        completionTokens: json['completionTokens'] as int?,
        totalTokens: json['totalTokens'] as int?,
        providerModel: json['providerModel'] as String,
      );
}

final class ChapterQualityReportRecord {
  const ChapterQualityReportRecord({
    required this.id,
    required this.projectId,
    required this.sceneScopeId,
    required this.chapterKey,
    required this.contentHash,
    required this.evaluatorVersion,
    required this.status,
    this.overallScore,
    this.layeredResult,
    this.tokenUsage,
    this.errorSummary,
    required this.evaluatedAtMs,
  });

  final String id;
  final String projectId;
  final String sceneScopeId;
  final String chapterKey;
  final String contentHash;
  final String evaluatorVersion;
  final QualityReportStatus status;
  final double? overallScore;
  final LayeredQualityResult? layeredResult;
  final ChapterQualityTokenUsage? tokenUsage;
  final String? errorSummary;
  final int evaluatedAtMs;

  PublishingPlatformTrack? get platformTrack {
    final separator = evaluatorVersion.indexOf(':');
    if (separator <= 0) return null;
    final prefix = evaluatorVersion.substring(0, separator);
    for (final track in PublishingPlatformTrack.values) {
      if (track.name == prefix) return track;
    }
    return null;
  }

  static const _unchanged = Object();

  ChapterQualityReportRecord copyWith({
    String? id,
    String? projectId,
    String? sceneScopeId,
    String? chapterKey,
    String? contentHash,
    String? evaluatorVersion,
    QualityReportStatus? status,
    Object? overallScore = _unchanged,
    Object? layeredResult = _unchanged,
    Object? tokenUsage = _unchanged,
    Object? errorSummary = _unchanged,
    int? evaluatedAtMs,
  }) => ChapterQualityReportRecord(
    id: id ?? this.id,
    projectId: projectId ?? this.projectId,
    sceneScopeId: sceneScopeId ?? this.sceneScopeId,
    chapterKey: chapterKey ?? this.chapterKey,
    contentHash: contentHash ?? this.contentHash,
    evaluatorVersion: evaluatorVersion ?? this.evaluatorVersion,
    status: status ?? this.status,
    overallScore: identical(overallScore, _unchanged)
        ? this.overallScore
        : (overallScore as num?)?.toDouble(),
    layeredResult: identical(layeredResult, _unchanged)
        ? this.layeredResult
        : layeredResult as LayeredQualityResult?,
    tokenUsage: identical(tokenUsage, _unchanged)
        ? this.tokenUsage
        : tokenUsage as ChapterQualityTokenUsage?,
    errorSummary: identical(errorSummary, _unchanged)
        ? this.errorSummary
        : errorSummary as String?,
    evaluatedAtMs: evaluatedAtMs ?? this.evaluatedAtMs,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'projectId': projectId,
    'sceneScopeId': sceneScopeId,
    'chapterKey': chapterKey,
    'contentHash': contentHash,
    'evaluatorVersion': evaluatorVersion,
    'status': status.name,
    'overallScore': overallScore,
    'layeredResult': layeredResult?.toJson(),
    'tokenUsage': tokenUsage?.toJson(),
    'errorSummary': errorSummary,
    'evaluatedAtMs': evaluatedAtMs,
  };

  factory ChapterQualityReportRecord.fromJson(Map<String, Object?> json) {
    final layeredResult = json['layeredResult'] as Map<String, Object?>?;
    final tokenUsage = json['tokenUsage'] as Map<String, Object?>?;
    return ChapterQualityReportRecord(
      id: json['id'] as String,
      projectId: json['projectId'] as String,
      sceneScopeId: json['sceneScopeId'] as String,
      chapterKey: json['chapterKey'] as String,
      contentHash: json['contentHash'] as String,
      evaluatorVersion: json['evaluatorVersion'] as String,
      status: QualityReportStatus.values.byName(json['status'] as String),
      overallScore: (json['overallScore'] as num?)?.toDouble(),
      layeredResult: layeredResult == null
          ? null
          : LayeredQualityResult.fromJson(layeredResult),
      tokenUsage: tokenUsage == null
          ? null
          : ChapterQualityTokenUsage.fromJson(tokenUsage),
      errorSummary: json['errorSummary'] as String?,
      evaluatedAtMs: json['evaluatedAtMs'] as int,
    );
  }
}

final class ChapterQualityComparison {
  ChapterQualityComparison({required this.previous, required this.current}) {
    final previousResult = previous.layeredResult;
    final currentResult = current.layeredResult;
    if (previousResult == null || currentResult == null) {
      throw ArgumentError('Both reports must contain a quality result');
    }
    overallDelta =
        currentResult.craft.craftOverall - previousResult.craft.craftOverall;
    dimensionDeltas = Map.unmodifiable({
      for (final dimension in CraftScore.weights.keys)
        dimension:
            currentResult.craft.dimensions[dimension]! -
            previousResult.craft.dimensions[dimension]!,
    });
    final before = previousResult.findings.map(_findingKey).toSet();
    final after = currentResult.findings.map(_findingKey).toSet();
    resolvedFindingsCount = before.difference(after).length;
    newFindingsCount = after.difference(before).length;
  }

  final ChapterQualityReportRecord previous;
  final ChapterQualityReportRecord current;
  late final double overallDelta;
  late final Map<String, double> dimensionDeltas;
  late final int resolvedFindingsCount;
  late final int newFindingsCount;

  static (QualityFindingClass, QualityAxis, String, String) _findingKey(
    QualityFinding finding,
  ) => (
    finding.findingClass,
    finding.axis,
    finding.code,
    _normalizeFindingKey(finding),
  );

  static String _normalizeFindingKey(QualityFinding finding) {
    String normalize(String text) =>
        text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final excerpts = {
      for (final span in finding.evidence) normalize(span.localExcerpt),
    }.toList()..sort();
    return [normalize(finding.claim), ...excerpts].join('\n');
  }
}

import 'package:novel_writer/app/llm/app_llm_canonical_hash.dart';
import 'package:novel_writer/features/story_generation/domain/literary_quality_models.dart';

enum AnchorMatchState {
  exact('exact'),
  reanchored('reanchored'),
  needsRelocation('needsRelocation');

  const AnchorMatchState(this.wire);

  final String wire;

  static AnchorMatchState fromWire(String wire) => values.firstWhere(
    (state) => state.wire == wire,
    orElse: () => throw FormatException('Unknown anchor match state: $wire'),
  );
}

/// A selection in a scene identified by `projectId::sceneId`.
/// Offsets are UTF-16 code units, with an exclusive end.
final class ReviewAnchor {
  const ReviewAnchor({
    required this.id,
    required this.sceneScopeId,
    required this.quotedText,
    required this.prefixContext,
    required this.suffixContext,
    required this.startOffset,
    required this.endOffset,
    required this.sourceVersionHash,
    this.matchState = AnchorMatchState.exact,
    this.lastResolvedStart,
    this.lastResolvedEnd,
    String? resolvedQuotedText,
    ({String digest, String excerpt})? sourceEvidence,
  }) : _resolvedQuotedText = resolvedQuotedText,
       _sourceEvidence = sourceEvidence;

  factory ReviewAnchor.fromSelection({
    required String id,
    required String sceneScopeId,
    required String documentText,
    required int startOffset,
    required int endOffset,
    int contextRadius = 32,
    String? sourceVersionHash,
  }) {
    if (startOffset > endOffset) {
      throw ArgumentError.value(endOffset, 'endOffset', 'precedes startOffset');
    }
    RangeError.checkNotNegative(contextRadius, 'contextRadius');
    final start = startOffset.clamp(0, documentText.length);
    final end = endOffset.clamp(0, documentText.length);
    if (_splitsSurrogatePair(documentText, start) ||
        _splitsSurrogatePair(documentText, end)) {
      throw ArgumentError('Selection splits a UTF-16 surrogate pair');
    }
    var prefixStart = (start - contextRadius).clamp(0, start);
    var suffixEnd = end + contextRadius.clamp(0, documentText.length - end);
    if (_splitsSurrogatePair(documentText, prefixStart)) prefixStart++;
    if (_splitsSurrogatePair(documentText, suffixEnd)) suffixEnd--;
    return ReviewAnchor(
      id: id,
      sceneScopeId: sceneScopeId,
      quotedText: documentText.substring(start, end),
      prefixContext: documentText.substring(prefixStart, start),
      suffixContext: documentText.substring(end, suffixEnd),
      startOffset: start,
      endOffset: end,
      sourceVersionHash: sourceVersionHash ?? hashDocument(documentText),
    );
  }

  factory ReviewAnchor.fromTextEvidenceSpan({
    required String id,
    required String sceneScopeId,
    required String documentText,
    required TextEvidenceSpan span,
    String? sourceVersionHash,
  }) {
    RangeError.checkValidRange(
      span.startOffset,
      span.endOffset,
      documentText.length,
    );
    final anchor = ReviewAnchor.fromSelection(
      id: id,
      sceneScopeId: sceneScopeId,
      documentText: documentText,
      startOffset: span.startOffset,
      endOffset: span.endOffset,
      sourceVersionHash: sourceVersionHash,
    );
    if (span.localExcerpt == anchor.quotedText &&
        span.excerptDigest ==
            _hashEvidence(
              span.startOffset,
              span.endOffset,
              span.localExcerpt,
            )) {
      return anchor;
    }
    return anchor.copyWith(
      sourceEvidence: (digest: span.excerptDigest, excerpt: span.localExcerpt),
    );
  }

  final String id;
  final String sceneScopeId;
  final String quotedText;
  final String prefixContext;
  final String suffixContext;
  final int startOffset;
  final int endOffset;
  final String sourceVersionHash;
  final AnchorMatchState matchState;
  final int? lastResolvedStart;
  final int? lastResolvedEnd;
  final String? _resolvedQuotedText;
  // Needed only to round-trip evidence supplied by another producer.
  final ({String digest, String excerpt})? _sourceEvidence;

  static String hashDocument(String documentText) =>
      AppLlmCanonicalHash.domainHash('workbench.manuscript.v1', documentText);

  int? get effectiveStart => switch (matchState) {
    AnchorMatchState.exact => startOffset,
    AnchorMatchState.reanchored => lastResolvedStart,
    AnchorMatchState.needsRelocation => null,
  };

  int? get effectiveEnd => switch (matchState) {
    AnchorMatchState.exact => endOffset,
    AnchorMatchState.reanchored => lastResolvedEnd,
    AnchorMatchState.needsRelocation => null,
  };

  bool get isResolved => effectiveStart != null && effectiveEnd != null;

  TextEvidenceSpan? toTextEvidenceSpan() {
    final start = effectiveStart;
    final end = effectiveEnd;
    if (start == null || end == null || start == end) return null;

    final excerpt = matchState == AnchorMatchState.reanchored
        ? _resolvedQuotedText ?? quotedText
        : quotedText;
    final evidence =
        start == startOffset && end == endOffset && excerpt == quotedText
        ? _sourceEvidence
        : null;
    return TextEvidenceSpan(
      startOffset: start,
      endOffset: end,
      excerptDigest: evidence?.digest ?? _hashEvidence(start, end, excerpt),
      localExcerpt: evidence?.excerpt ?? excerpt,
    );
  }

  // Matches SceneLiteraryQualityOutputParser's digest for an evidence span.
  static String _hashEvidence(int start, int end, String excerpt) =>
      AppLlmCanonicalHash.domainHash('literary-text-evidence-span-v1', {
        'startOffset': start,
        'endOffset': end,
        'localExcerpt': excerpt,
      });

  static const _unchanged = Object();

  ReviewAnchor copyWith({
    String? id,
    String? sceneScopeId,
    String? quotedText,
    String? prefixContext,
    String? suffixContext,
    int? startOffset,
    int? endOffset,
    String? sourceVersionHash,
    AnchorMatchState? matchState,
    Object? lastResolvedStart = _unchanged,
    Object? lastResolvedEnd = _unchanged,
    Object? resolvedQuotedText = _unchanged,
    ({String digest, String excerpt})? sourceEvidence,
  }) => ReviewAnchor(
    id: id ?? this.id,
    sceneScopeId: sceneScopeId ?? this.sceneScopeId,
    quotedText: quotedText ?? this.quotedText,
    prefixContext: prefixContext ?? this.prefixContext,
    suffixContext: suffixContext ?? this.suffixContext,
    startOffset: startOffset ?? this.startOffset,
    endOffset: endOffset ?? this.endOffset,
    sourceVersionHash: sourceVersionHash ?? this.sourceVersionHash,
    matchState: matchState ?? this.matchState,
    lastResolvedStart: identical(lastResolvedStart, _unchanged)
        ? this.lastResolvedStart
        : lastResolvedStart as int?,
    lastResolvedEnd: identical(lastResolvedEnd, _unchanged)
        ? this.lastResolvedEnd
        : lastResolvedEnd as int?,
    resolvedQuotedText: identical(resolvedQuotedText, _unchanged)
        ? _resolvedQuotedText
        : resolvedQuotedText as String?,
    sourceEvidence:
        sourceEvidence ??
        ((quotedText == null || quotedText == this.quotedText) &&
                (startOffset == null || startOffset == this.startOffset) &&
                (endOffset == null || endOffset == this.endOffset)
            ? _sourceEvidence
            : null),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'sceneScopeId': sceneScopeId,
    'quotedText': quotedText,
    'prefixContext': prefixContext,
    'suffixContext': suffixContext,
    'startOffset': startOffset,
    'endOffset': endOffset,
    'sourceVersionHash': sourceVersionHash,
    'matchState': matchState.wire,
    if (lastResolvedStart != null) 'lastResolvedStart': lastResolvedStart,
    if (lastResolvedEnd != null) 'lastResolvedEnd': lastResolvedEnd,
    if (_resolvedQuotedText != null) 'resolvedQuotedText': _resolvedQuotedText,
    if (_sourceEvidence case final evidence?)
      'sourceEvidence': {
        'digest': evidence.digest,
        'excerpt': evidence.excerpt,
      },
  };

  factory ReviewAnchor.fromJson(Map<String, Object?> json) {
    final evidence = json['sourceEvidence'] as Map<String, Object?>?;
    return ReviewAnchor(
      id: json['id'] as String,
      sceneScopeId: json['sceneScopeId'] as String,
      quotedText: json['quotedText'] as String,
      prefixContext: json['prefixContext'] as String,
      suffixContext: json['suffixContext'] as String,
      startOffset: json['startOffset'] as int,
      endOffset: json['endOffset'] as int,
      sourceVersionHash: json['sourceVersionHash'] as String,
      matchState: AnchorMatchState.fromWire(json['matchState'] as String),
      lastResolvedStart: json['lastResolvedStart'] as int?,
      lastResolvedEnd: json['lastResolvedEnd'] as int?,
      resolvedQuotedText: json['resolvedQuotedText'] as String?,
      sourceEvidence: evidence == null
          ? null
          : (
              digest: evidence['digest'] as String,
              excerpt: evidence['excerpt'] as String,
            ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReviewAnchor &&
      id == other.id &&
      sceneScopeId == other.sceneScopeId &&
      quotedText == other.quotedText &&
      prefixContext == other.prefixContext &&
      suffixContext == other.suffixContext &&
      startOffset == other.startOffset &&
      endOffset == other.endOffset &&
      sourceVersionHash == other.sourceVersionHash &&
      matchState == other.matchState &&
      lastResolvedStart == other.lastResolvedStart &&
      lastResolvedEnd == other.lastResolvedEnd &&
      _resolvedQuotedText == other._resolvedQuotedText &&
      _sourceEvidence == other._sourceEvidence;

  @override
  int get hashCode => Object.hash(
    id,
    sceneScopeId,
    quotedText,
    prefixContext,
    suffixContext,
    startOffset,
    endOffset,
    sourceVersionHash,
    matchState,
    lastResolvedStart,
    lastResolvedEnd,
    _resolvedQuotedText,
    _sourceEvidence,
  );
}

bool _splitsSurrogatePair(String text, int offset) =>
    offset > 0 &&
    offset < text.length &&
    (text.codeUnitAt(offset) & 0xfc00) == 0xdc00;

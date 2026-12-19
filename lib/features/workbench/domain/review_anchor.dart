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
    this.finalQuotedText,
    this.finalPrefixContext = '',
    this.finalSuffixContext = '',
    this.historicalOnly = false,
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
    RangeError.checkValidRange(startOffset, endOffset, documentText.length);
    RangeError.checkNotNegative(contextRadius, 'contextRadius');
    if (_splitsSurrogatePair(documentText, startOffset) ||
        _splitsSurrogatePair(documentText, endOffset)) {
      throw ArgumentError('Selection splits a UTF-16 surrogate pair');
    }
    var prefixStart = (startOffset - contextRadius).clamp(0, startOffset);
    var suffixEnd =
        endOffset + contextRadius.clamp(0, documentText.length - endOffset);
    if (_splitsSurrogatePair(documentText, prefixStart)) prefixStart++;
    if (_splitsSurrogatePair(documentText, suffixEnd)) suffixEnd--;
    return ReviewAnchor(
      id: id,
      sceneScopeId: sceneScopeId,
      quotedText: documentText.substring(startOffset, endOffset),
      prefixContext: documentText.substring(prefixStart, startOffset),
      suffixContext: documentText.substring(endOffset, suffixEnd),
      startOffset: startOffset,
      endOffset: endOffset,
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
            TextEvidenceSpan.computeExcerptDigest(
              startOffset: span.startOffset,
              endOffset: span.endOffset,
              localExcerpt: span.localExcerpt,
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
  final String? finalQuotedText;
  final String finalPrefixContext;
  final String finalSuffixContext;
  final bool historicalOnly;
  // Needed only to round-trip evidence supplied by another producer.
  final ({String digest, String excerpt})? _sourceEvidence;

  String? get resolvedQuotedText => _resolvedQuotedText;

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
      excerptDigest:
          evidence?.digest ??
          TextEvidenceSpan.computeExcerptDigest(
            startOffset: start,
            endOffset: end,
            localExcerpt: excerpt,
          ),
      localExcerpt: evidence?.excerpt ?? excerpt,
    );
  }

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
    Object? finalQuotedText = _unchanged,
    String? finalPrefixContext,
    String? finalSuffixContext,
    bool? historicalOnly,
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
    finalQuotedText: identical(finalQuotedText, _unchanged)
        ? this.finalQuotedText
        : finalQuotedText as String?,
    finalPrefixContext: finalPrefixContext ?? this.finalPrefixContext,
    finalSuffixContext: finalSuffixContext ?? this.finalSuffixContext,
    historicalOnly: historicalOnly ?? this.historicalOnly,
    sourceEvidence:
        sourceEvidence ??
        ((quotedText == null || quotedText == this.quotedText) &&
                (startOffset == null || startOffset == this.startOffset) &&
                (endOffset == null || endOffset == this.endOffset)
            ? _sourceEvidence
            : null),
  );

  ReviewAnchor withResolvedRange({
    required String documentText,
    required int startOffset,
    required int endOffset,
    String? resolvedText,
  }) {
    final selection = ReviewAnchor.fromSelection(
      id: id,
      sceneScopeId: sceneScopeId,
      documentText: documentText,
      startOffset: startOffset,
      endOffset: endOffset,
      sourceVersionHash: sourceVersionHash,
    );
    final distinctFinal =
        resolvedText != null &&
        resolvedText.isNotEmpty &&
        resolvedText != quotedText;
    final excerpt = documentText.substring(startOffset, endOffset);
    return copyWith(
      matchState: AnchorMatchState.reanchored,
      lastResolvedStart: startOffset,
      lastResolvedEnd: endOffset,
      resolvedQuotedText: excerpt == quotedText
          ? null
          : resolvedText ?? excerpt,
      finalQuotedText: distinctFinal ? resolvedText : null,
      finalPrefixContext: selection.prefixContext,
      finalSuffixContext: selection.suffixContext,
    );
  }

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
    if (finalQuotedText != null) 'finalQuotedText': finalQuotedText,
    if (finalPrefixContext.isNotEmpty) 'finalPrefixContext': finalPrefixContext,
    if (finalSuffixContext.isNotEmpty) 'finalSuffixContext': finalSuffixContext,
    if (historicalOnly) 'historicalOnly': true,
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
      finalQuotedText: json['finalQuotedText'] as String?,
      finalPrefixContext: json['finalPrefixContext'] as String? ?? '',
      finalSuffixContext: json['finalSuffixContext'] as String? ?? '',
      historicalOnly: json['historicalOnly'] as bool? ?? false,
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
      finalQuotedText == other.finalQuotedText &&
      finalPrefixContext == other.finalPrefixContext &&
      finalSuffixContext == other.finalSuffixContext &&
      historicalOnly == other.historicalOnly &&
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
    finalQuotedText,
    finalPrefixContext,
    finalSuffixContext,
    historicalOnly,
    _sourceEvidence,
  );
}

bool _splitsSurrogatePair(String text, int offset) =>
    offset > 0 &&
    offset < text.length &&
    (text.codeUnitAt(offset) & 0xfc00) == 0xdc00;

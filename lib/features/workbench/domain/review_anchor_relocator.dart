import 'dart:math' as math;

import 'package:diff_match_patch/diff_match_patch.dart' as dmp;

import 'review_anchor.dart';

enum AnchorRelocationStrategy {
  exactHash,
  exactContext,
  scoredContext,
  fuzzy,
  needsRelocation,
}

final class ReviewAnchorRelocationResult {
  const ReviewAnchorRelocationResult({
    required this.anchor,
    required this.confidence,
    required this.strategy,
  });

  final ReviewAnchor anchor;
  final double confidence;
  final AnchorRelocationStrategy strategy;
}

final class ReviewAnchorRelocator {
  const ReviewAnchorRelocator();

  static const _maximumEditPercent = 22;
  static const _minimumSimilarity = 1 - _maximumEditPercent / 100;
  // Require a ten-point lead before choosing between distinct occurrences.
  static const _minimumLead = 0.10;

  ReviewAnchorRelocationResult relocate(
    ReviewAnchor anchor, {
    required String currentText,
    String? currentHash,
  }) {
    if (anchor.historicalOnly) return _unresolved(anchor);

    final quote = anchor.quotedText;
    final start = anchor.startOffset;
    final end = anchor.endOffset;
    if ((currentHash ?? ReviewAnchor.hashDocument(currentText)) ==
            anchor.sourceVersionHash &&
        start >= 0 &&
        start <= end &&
        end <= currentText.length &&
        currentText.substring(start, end) == quote) {
      return ReviewAnchorRelocationResult(
        anchor: anchor.copyWith(
          matchState: AnchorMatchState.exact,
          lastResolvedStart: null,
          lastResolvedEnd: null,
          resolvedQuotedText: null,
        ),
        confidence: 1,
        strategy: AnchorRelocationStrategy.exactHash,
      );
    }

    final finalText = anchor.finalQuotedText;
    final hasDistinctFinal =
        finalText != null && finalText.isNotEmpty && finalText != quote;
    final hasFinalContext =
        anchor.finalPrefixContext.isNotEmpty ||
        anchor.finalSuffixContext.isNotEmpty;
    final hasFinalTarget = hasDistinctFinal || hasFinalContext;
    final finalTarget = hasDistinctFinal ? finalText : quote;
    final finalPrefix = hasFinalContext
        ? anchor.finalPrefixContext
        : anchor.prefixContext;
    final finalSuffix = hasFinalContext
        ? anchor.finalSuffixContext
        : anchor.suffixContext;
    final hasOriginalContext =
        anchor.prefixContext.isNotEmpty || anchor.suffixContext.isNotEmpty;

    final originalExact = !hasDistinctFinal || hasOriginalContext
        ? _matchFullContext(
            anchor,
            target: quote,
            prefix: anchor.prefixContext,
            suffix: anchor.suffixContext,
            currentText: currentText,
          )
        : null;
    final finalExact = hasFinalTarget
        ? _matchFullContext(
            anchor,
            target: finalTarget,
            prefix: finalPrefix,
            suffix: finalSuffix,
            currentText: currentText,
          )
        : null;
    if (originalExact != null && finalExact != null) {
      return anchor.resolvedQuotedText != null ? finalExact : originalExact;
    }
    if (finalExact != null) return finalExact;
    if (originalExact != null) return originalExact;

    // A caret can move with its exact surroundings. There is no quote to align.
    if (quote.isEmpty) return _unresolved(anchor);

    if (hasDistinctFinal) {
      final finalCandidate = _candidateForTarget(
        finalText,
        currentText,
        prefix: finalPrefix,
        suffix: finalSuffix,
      );
      final originalCandidate = hasOriginalContext
          ? _candidateForTarget(
              quote,
              currentText,
              prefix: anchor.prefixContext,
              suffix: anchor.suffixContext,
            )
          : null;
      if (finalCandidate == null && originalCandidate == null) {
        return _unresolved(anchor);
      }
      final ({_Candidate candidate, AnchorRelocationStrategy strategy}) chosen;
      if (finalCandidate == null) {
        chosen = originalCandidate!;
      } else if (originalCandidate == null) {
        chosen = finalCandidate;
      } else if ((finalCandidate.candidate.score -
                  originalCandidate.candidate.score)
              .abs() <
          _minimumLead) {
        chosen = anchor.resolvedQuotedText != null
            ? finalCandidate
            : originalCandidate;
      } else {
        chosen =
            finalCandidate.candidate.score > originalCandidate.candidate.score
            ? finalCandidate
            : originalCandidate;
      }
      return _resolved(
        anchor,
        chosen.candidate.start,
        chosen.candidate.end,
        currentText,
        chosen.candidate.score,
        chosen.strategy,
      );
    }

    final context = _ContextMatcher(
      prefix: hasFinalContext ? finalPrefix : anchor.prefixContext,
      suffix: hasFinalContext ? finalSuffix : anchor.suffixContext,
      text: currentText,
    );
    final exactQuotes = <_Candidate>[];
    for (
      var offset = currentText.indexOf(quote);
      offset >= 0;
      offset = currentText.indexOf(quote, offset + 1)
    ) {
      final end = offset + quote.length;
      final contextScore = context.at(offset, end);
      exactQuotes.add(_Candidate(offset, end, contextScore, contextScore));
    }
    final exact = exactQuotes.length == 1
        ? exactQuotes.single
        : _bestCandidate(exactQuotes, quote.length);
    if (exact != null &&
        (exactQuotes.length > 1 || exact.contextScore >= _minimumSimilarity)) {
      return _resolved(
        anchor,
        exact.start,
        exact.end,
        currentText,
        exact.score,
        AnchorRelocationStrategy.scoredContext,
      );
    }

    final fuzzy = _bestCandidate(
      _fuzzyCandidates(quote, currentText, context).toList(),
      quote.length,
      fuzzy: true,
    );
    if (exact != null) {
      // A unique intact quote survives edits to the surrounding paragraphs.
      // Only replace it with a fuzzy match when an edited copy has stronger
      // surrounding context at a different span.
      if (fuzzy != null &&
          (fuzzy.start != exact.start || fuzzy.end != exact.end) &&
          fuzzy.score > exact.contextScore) {
        return _resolved(
          anchor,
          fuzzy.start,
          fuzzy.end,
          currentText,
          fuzzy.score,
          AnchorRelocationStrategy.fuzzy,
        );
      }
      return _resolved(
        anchor,
        exact.start,
        exact.end,
        currentText,
        exact.score,
        AnchorRelocationStrategy.scoredContext,
      );
    }
    if (fuzzy == null) return _unresolved(anchor);
    return _resolved(
      anchor,
      fuzzy.start,
      fuzzy.end,
      currentText,
      fuzzy.score,
      AnchorRelocationStrategy.fuzzy,
    );
  }

  static List<_Candidate> _exactMatches(
    String target,
    String currentText,
    _ContextMatcher context,
  ) {
    final matches = <_Candidate>[];
    for (
      var offset = currentText.indexOf(target);
      offset >= 0;
      offset = currentText.indexOf(target, offset + 1)
    ) {
      final end = offset + target.length;
      final contextScore = context.at(offset, end);
      matches.add(_Candidate(offset, end, contextScore, contextScore));
    }
    return matches;
  }

  static _Candidate? _selectRequiredThreshold(
    List<_Candidate> matches,
    int targetLength,
  ) {
    if (matches.isEmpty) return null;
    if (matches.length == 1) {
      return matches.single.contextScore >= _minimumSimilarity
          ? matches.single
          : null;
    }
    return _bestCandidate(matches, targetLength);
  }

  static ({_Candidate candidate, AnchorRelocationStrategy strategy})?
  _candidateForTarget(
    String target,
    String currentText, {
    required String prefix,
    required String suffix,
  }) {
    final context = _ContextMatcher(
      prefix: prefix,
      suffix: suffix,
      text: currentText,
    );
    final exact = _selectRequiredThreshold(
      _exactMatches(target, currentText, context),
      target.length,
    );
    if (exact != null) {
      return (
        candidate: exact,
        strategy: AnchorRelocationStrategy.scoredContext,
      );
    }
    final fuzzy = _bestCandidate(
      _fuzzyCandidates(target, currentText, context).toList(),
      target.length,
      fuzzy: true,
    );
    if (fuzzy == null) return null;
    return (candidate: fuzzy, strategy: AnchorRelocationStrategy.fuzzy);
  }

  ReviewAnchorRelocationResult? _matchFullContext(
    ReviewAnchor anchor, {
    required String target,
    required String prefix,
    required String suffix,
    required String currentText,
  }) {
    final fullContext = '$prefix$target$suffix';
    if (fullContext.isEmpty) return null;
    final contextStart = currentText.indexOf(fullContext);
    if (contextStart < 0) return null;
    if (currentText.indexOf(fullContext, contextStart + 1) >= 0) return null;
    final targetStart = contextStart + prefix.length;
    return _resolved(
      anchor,
      targetStart,
      targetStart + target.length,
      currentText,
      1,
      AnchorRelocationStrategy.exactContext,
    );
  }

  List<ReviewAnchorRelocationResult> relocateAll(
    List<ReviewAnchor> anchors, {
    required String currentText,
    String? currentHash,
  }) {
    if (anchors.isEmpty) return [];
    final hash = currentHash ?? ReviewAnchor.hashDocument(currentText);
    return [
      for (final anchor in anchors)
        relocate(anchor, currentText: currentText, currentHash: hash),
    ];
  }

  static ReviewAnchorRelocationResult _resolved(
    ReviewAnchor anchor,
    int start,
    int end,
    String text,
    double confidence,
    AnchorRelocationStrategy strategy,
  ) {
    final excerpt = text.substring(start, end);
    return ReviewAnchorRelocationResult(
      anchor: anchor.copyWith(
        matchState: AnchorMatchState.reanchored,
        lastResolvedStart: start,
        lastResolvedEnd: end,
        resolvedQuotedText: excerpt == anchor.quotedText ? null : excerpt,
      ),
      confidence: confidence,
      strategy: strategy,
    );
  }

  static ReviewAnchorRelocationResult _unresolved(ReviewAnchor anchor) =>
      ReviewAnchorRelocationResult(
        anchor: anchor.copyWith(
          matchState: AnchorMatchState.needsRelocation,
          lastResolvedStart: null,
          lastResolvedEnd: null,
          resolvedQuotedText: null,
        ),
        confidence: 0,
        strategy: AnchorRelocationStrategy.needsRelocation,
      );

  static _Candidate? _bestCandidate(
    List<_Candidate> candidates,
    int quoteLength, {
    bool fuzzy = false,
  }) {
    _Candidate? best;
    for (final candidate in candidates) {
      if (best == null ||
          candidate.score > best.score ||
          (candidate.score == best.score &&
              (candidate.length - quoteLength).abs() <
                  (best.length - quoteLength).abs())) {
        best = candidate;
      }
    }
    if (best == null || best.contextScore < _minimumSimilarity) {
      return null;
    }
    for (final candidate in candidates) {
      if (identical(candidate, best) ||
          best.score - candidate.score >= _minimumLead) {
        continue;
      }
      if (!fuzzy || !candidate.isBoundaryVariationOf(best)) return null;
    }
    return best;
  }

  static Iterable<_Candidate> _fuzzyCandidates(
    String quote,
    String text,
    _ContextMatcher context,
  ) sync* {
    final length = quote.length;
    final maxEdits = length * _maximumEditPercent ~/ 100;
    final minimumEnd = length - maxEdits;
    if (text.length < minimumEnd) return;

    // Each edit touches at most one partition, so at least seedCount -
    // maxEdits partitions still match exactly. Extra hits only widen the scan.
    final boundaries = List<int>.filled(text.length + 2, 0);
    final seedCount = 2 * maxEdits + 1;
    final requiredSeeds = seedCount - maxEdits;
    for (var index = 0; index < seedCount; index++) {
      final seedStart = length * index ~/ seedCount;
      final seedEnd = length * (index + 1) ~/ seedCount;
      final seed = quote.substring(seedStart, seedEnd);
      final remainingLength = length - seedStart;
      for (
        var hit = text.indexOf(seed);
        hit >= 0;
        hit = text.indexOf(seed, hit + 1)
      ) {
        final earliestEnd = math.max(
          minimumEnd,
          hit + remainingLength - maxEdits,
        );
        final latestEnd = math.min(
          text.length,
          hit + remainingLength + maxEdits,
        );
        if (earliestEnd <= latestEnd) {
          boundaries[earliestEnd]++;
          boundaries[latestEnd + 1]--;
        }
      }
    }

    // Merge windows whose required lookbehind overlaps so each part of the
    // manuscript is scanned once, even when many seeds point to it.
    final lookbehind = length + maxEdits;
    var covered = 0;
    int? from;
    var to = 0;
    for (var end = minimumEnd; end <= text.length; end++) {
      covered += boundaries[end];
      if (covered < requiredSeeds) continue;
      if (from == null || end - 1 - lookbehind > to) {
        if (from != null) {
          yield* _scanFuzzyCandidates(quote, text, context, from, to, maxEdits);
        }
        from = end - 1;
      }
      to = end;
    }
    if (from != null) {
      yield* _scanFuzzyCandidates(quote, text, context, from, to, maxEdits);
    }
  }

  /// Align the quote to substrings ending in (from, to] using edit distance.
  /// A rolling row tracks the start of each best alignment. This also handles
  /// quotes longer than the bit-width of diff_match_patch's match algorithm.
  static Iterable<_Candidate> _scanFuzzyCandidates(
    String quote,
    String text,
    _ContextMatcher context,
    int from,
    int to,
    int maxEdits,
  ) sync* {
    final length = quote.length;
    final scanStart = math.max(0, from - length - maxEdits);
    var previousEdits = List<int>.generate(length + 1, (index) => index);
    var previousStarts = List<int>.filled(length + 1, scanStart);
    var edits = List<int>.filled(length + 1, 0);
    var starts = List<int>.filled(length + 1, 0);

    for (var end = scanStart + 1; end <= to; end++) {
      final unit = text.codeUnitAt(end - 1);
      starts[0] = end;
      for (var index = 1; index <= length; index++) {
        var cost =
            previousEdits[index - 1] +
            (quote.codeUnitAt(index - 1) == unit ? 0 : 1);
        var start = previousStarts[index - 1];
        final insert = previousEdits[index] + 1;
        if (insert < cost ||
            (insert == cost &&
                context.prefersStart(previousStarts[index], start))) {
          cost = insert;
          start = previousStarts[index];
        }
        final delete = edits[index - 1] + 1;
        if (delete < cost ||
            (delete == cost &&
                context.prefersStart(starts[index - 1], start))) {
          cost = delete;
          start = starts[index - 1];
        }
        edits[index] = cost;
        starts[index] = start;
      }

      final start = starts[length];
      if (end > from &&
          edits[length] <= maxEdits &&
          _atCharacterBoundary(text, start) &&
          _atCharacterBoundary(text, end)) {
        final similarity = 1 - edits[length] / length;
        final contextScore = context.at(start, end);
        yield _Candidate(
          start,
          end,
          contextScore,
          (similarity + contextScore) / 2,
        );
      }
      (previousEdits, edits) = (edits, previousEdits);
      (previousStarts, starts) = (starts, previousStarts);
    }
  }

  static bool _atCharacterBoundary(String text, int offset) =>
      offset == text.length || (text.codeUnitAt(offset) & 0xfc00) != 0xdc00;
}

final class _Candidate {
  const _Candidate(this.start, this.end, this.contextScore, this.score);

  final int start;
  final int end;
  final double contextScore;
  final double score;

  int get length => end - start;

  bool isBoundaryVariationOf(_Candidate other) {
    final overlap = math.min(end, other.end) - math.max(start, other.start);
    // Trimmed and extended alignments of one occurrence share most of the
    // span. Two equally strong, shifted alignments remain ambiguous.
    return overlap * 2 > math.max(length, other.length) &&
        (score != other.score || start == other.start || end == other.end);
  }
}

final class _ContextMatcher {
  _ContextMatcher({
    required this.prefix,
    required this.suffix,
    required this.text,
  });

  final String prefix;
  final String suffix;
  final String text;
  final _prefixScores = <int, double>{};

  bool prefersStart(int candidate, int current) =>
      candidate != current && _prefix(candidate) > _prefix(current);

  double at(int start, int end) {
    if (suffix.isEmpty) return _prefix(start);
    final suffixScore = _similarity(
      suffix,
      text.substring(end, math.min(text.length, end + suffix.length)),
    );
    return prefix.isEmpty ? suffixScore : (_prefix(start) + suffixScore) / 2;
  }

  double _prefix(int start) {
    if (prefix.isEmpty) return 1;
    return _prefixScores.putIfAbsent(
      start,
      () => _similarity(
        prefix,
        text.substring(math.max(0, start - prefix.length), start),
      ),
    );
  }

  static double _similarity(String expected, String actual) {
    if (expected == actual) return 1;
    final edits = dmp.levenshtein(
      dmp.diff(expected, actual, checklines: false, timeout: 0),
    );
    return 1 - edits / expected.length;
  }
}

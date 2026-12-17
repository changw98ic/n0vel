import 'dart:math';

import 'review_anchor.dart';
import 'review_anchor_relocator.dart';

enum DialogueClassification {
  spoken('人物对白'),
  monologue('内心独白'),
  written('书写内容'),
  quoteOrTerm('引用或术语'),
  excluded('排除本条');

  const DialogueClassification(this.label);

  final String label;
}

final class DialogueSegment {
  const DialogueSegment({
    required this.index,
    required this.startOffset,
    required this.endOffset,
    required this.quoteText,
    required this.innerText,
    required this.paragraphIndex,
    this.speaker,
    this.isSpeakerManual = false,
    this.speakerOverrideId,
    this.classification,
  });

  final int index;
  final int startOffset;
  final int endOffset;
  final String quoteText;
  final String innerText;
  final int paragraphIndex;
  final String? speaker;
  final bool isSpeakerManual;
  final String? speakerOverrideId;
  final DialogueClassification? classification;

  bool get isExcluded => classification == DialogueClassification.excluded;

  bool get isNonDialogue =>
      classification != null && classification != DialogueClassification.spoken;
}

enum DialogueDiagnosticKind { repeatedOpening, repeatedLine, excessiveLength }

final class DialogueDiagnostic {
  const DialogueDiagnostic({
    required this.segmentIndex,
    required this.startOffset,
    required this.endOffset,
    required this.kind,
    required this.message,
  });

  final int segmentIndex;
  final int startOffset;
  final int endOffset;
  final DialogueDiagnosticKind kind;
  final String message;
}

final class DialogueSpeakerOverride {
  const DialogueSpeakerOverride({
    required this.id,
    required this.sceneScopeId,
    required this.speakerName,
    required this.anchor,
    required this.updatedAtMs,
    this.classification = DialogueClassification.spoken,
  });

  final String id;
  final String sceneScopeId;
  final String speakerName;
  final ReviewAnchor anchor;
  final int updatedAtMs;
  final DialogueClassification classification;
}

final class DialogueParser {
  const DialogueParser();

  static final _quotes = RegExp(
    r'“[^“”]*”|「[^「」]*」|『[^『』]*』|"(?:\\[^\r\n]|[^"\\\r\n])*"',
  );
  static final _paragraphs = RegExp(r'[^\r\n]+');
  static const _voice = r'(?:轻声|低声|冷声|沉声|柔声|大声|高声|小声|厉声|朗声|淡淡地|缓缓地|急忙|笑着)?';
  static const _speechVerb =
      r'(?:说(?:道)?|问(?:道)?|答(?:道)?|回答(?:道)?|回应(?:道)?|喊(?:道)?|叫(?:道)?|道|低语|嘀咕(?:道)?)';
  static const _englishSpeechVerb =
      r'(?:said|asked|replied|answered|whispered|shouted)';
  static final _openingEnd = RegExp(r'[，、；。！？：,.!?;:]');
  static final _whitespace = RegExp(r'\s+');
  static const _openingWindow = 5;
  static const _openingCharacters = 8;
  static const _monologueCharacters = 200;

  List<DialogueSegment> parse(
    String text, {
    List<String> knownCharacterNames = const [],
    List<DialogueSpeakerOverride> manualOverrides = const [],
  }) {
    final quotes = _quotes.allMatches(text).toList();
    final paragraphs = _paragraphs
        .allMatches(text)
        .where((paragraph) => paragraph.group(0)!.trim().isNotEmpty)
        .toList();
    final attributions = [
      for (final name in knownCharacterNames)
        if (name.isNotEmpty)
          (
            name: name,
            before: RegExp(
              r'(?:^|[。.!！？?；;，,：:])\s*'
              '${RegExp.escape(name)}'
              '(?:\\s*$_voice\\s*$_speechVerb\\s*[：:]|'
              '\\s+$_englishSpeechVerb\\s*[:,])'
              r'\s*$',
            ),
            after: RegExp(
              r'^\s*[，,]?\s*'
              '${RegExp.escape(name)}'
              '(?:\\s*$_voice\\s*$_speechVerb|\\s+$_englishSpeechVerb)'
              r'(?=\s*(?:$|[。.!！？?；;，,]))',
            ),
          ),
    ];
    final overrides = _resolveOverrides(text, manualOverrides);
    final segments = <DialogueSegment>[];
    var paragraphIndex = 0;
    var endParagraphIndex = 0;
    for (var index = 0; index < quotes.length; index++) {
      final quote = quotes[index];
      while (paragraphs[paragraphIndex].end <= quote.start) {
        paragraphIndex++;
      }
      final paragraph = paragraphs[paragraphIndex];
      final override = overrides[(quote.start, quote.end)];
      final overrideClassification = override?.classification;
      String? speaker;
      if (override != null) {
        speaker =
            overrideClassification == DialogueClassification.spoken &&
                override.speakerName.isNotEmpty
            ? override.speakerName
            : null;
      }
      if (override == null && attributions.isNotEmpty) {
        endParagraphIndex = max(endParagraphIndex, paragraphIndex);
        while (paragraphs[endParagraphIndex].end < quote.end) {
          endParagraphIndex++;
        }
        final endParagraph = paragraphs[endParagraphIndex];
        final beforeStart = index == 0
            ? paragraph.start
            : max(paragraph.start, quotes[index - 1].end);
        final afterEnd = index == quotes.length - 1
            ? endParagraph.end
            : min(endParagraph.end, quotes[index + 1].start);
        final before = text.substring(beforeStart, quote.start);
        final after = text.substring(quote.end, afterEnd);
        final candidates = {
          for (final attribution in attributions)
            if ((attribution.before.hasMatch(before) &&
                    (beforeStart == paragraph.start ||
                        !attribution.after.hasMatch(before))) ||
                (attribution.after.hasMatch(after) &&
                    (afterEnd == endParagraph.end ||
                        !attribution.before.hasMatch(after))))
              attribution.name,
        };
        if (candidates.length == 1) speaker = candidates.single;
      }
      segments.add(
        DialogueSegment(
          index: index + 1,
          startOffset: quote.start,
          endOffset: quote.end,
          quoteText: quote.group(0)!,
          innerText: text.substring(quote.start + 1, quote.end - 1),
          paragraphIndex: paragraphIndex + 1,
          speaker: speaker,
          isSpeakerManual: override != null,
          speakerOverrideId: override?.id,
          classification: overrideClassification,
        ),
      );
    }
    return segments;
  }

  Map<(int, int), DialogueSpeakerOverride> _resolveOverrides(
    String text,
    List<DialogueSpeakerOverride> overrides,
  ) {
    final matches = const ReviewAnchorRelocator().relocateAll([
      for (final override in overrides) override.anchor,
    ], currentText: text);
    final byRange = <(int, int), DialogueSpeakerOverride>{};
    for (var index = 0; index < matches.length; index++) {
      final anchor = matches[index].anchor;
      final start = anchor.effectiveStart;
      final end = anchor.effectiveEnd;
      if (start == null || end == null) continue;
      final override = overrides[index];
      final range = (start, end);
      final existing = byRange[range];
      if (existing == null ||
          override.updatedAtMs > existing.updatedAtMs ||
          (override.updatedAtMs == existing.updatedAtMs &&
              override.id.compareTo(existing.id) > 0)) {
        byRange[range] = override;
      }
    }
    return byRange;
  }

  List<DialogueSegment> filterBySpeaker(
    List<DialogueSegment> segments,
    String? speaker,
  ) => [
    for (final segment in segments)
      if (segment.speaker == speaker) segment,
  ];

  List<DialogueDiagnostic> detectIssues(List<DialogueSegment> segments) {
    final issues = <DialogueDiagnostic>[];
    final seenLines = <String>{};
    final lastOpening = <String, int>{};
    for (var index = 0; index < segments.length; index++) {
      final segment = segments[index];
      if (segment.isNonDialogue) continue;
      final line = segment.innerText.trim().replaceAll(_whitespace, ' ');
      if (line.isEmpty) continue;
      final opening = String.fromCharCodes(
        line.split(_openingEnd).first.trim().runes.take(_openingCharacters),
      );
      final previousOpening = lastOpening[opening];
      if (!seenLines.add(line)) {
        issues.add(
          _issue(segment, DialogueDiagnosticKind.repeatedLine, '对白与前文重复'),
        );
      } else if (opening.runes.length >= 2 &&
          previousOpening != null &&
          index - previousOpening <= _openingWindow) {
        issues.add(
          _issue(
            segment,
            DialogueDiagnosticKind.repeatedOpening,
            '近期对白使用了相同开头',
          ),
        );
      }
      lastOpening[opening] = index;
      if (line.replaceAll(' ', '').runes.length > _monologueCharacters) {
        issues.add(
          _issue(segment, DialogueDiagnosticKind.excessiveLength, '单条对白过长'),
        );
      }
    }
    return issues;
  }

  DialogueDiagnostic _issue(
    DialogueSegment segment,
    DialogueDiagnosticKind kind,
    String message,
  ) => DialogueDiagnostic(
    segmentIndex: segment.index,
    startOffset: segment.startOffset,
    endOffset: segment.endOffset,
    kind: kind,
    message: message,
  );
}

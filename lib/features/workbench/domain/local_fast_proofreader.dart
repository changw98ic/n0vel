import '../../story_generation/data/ai_cliche_detector.dart';
import '../../story_generation/data/canon_keeper.dart';
import '../../story_generation/data/scene_hard_gates.dart';
import '../../story_generation/domain/contracts/memory_policy.dart';
import '../../story_generation/domain/contracts/memory_writeback_gate.dart'
    show ProposedWrite;
import '../../story_generation/domain/memory_models.dart';
import 'review_anchor.dart';

enum LocalProofreadSeverity { error, warning, info }

enum LocalProofreadSource { cliche, hardGate, canon, punctuation }

final class LocalProofreadFinding {
  const LocalProofreadFinding({
    required this.id,
    required this.source,
    required this.severity,
    required this.title,
    required this.message,
    this.anchor,
  });

  final String id;
  final LocalProofreadSource source;
  final LocalProofreadSeverity severity;
  final String title;
  final String message;
  final ReviewAnchor? anchor;
}

final class LocalProofreadReport {
  const LocalProofreadReport({
    required this.findings,
    required this.clicheDensity,
    required this.dialogueRatio,
    required this.checkedAtMs,
  });

  final List<LocalProofreadFinding> findings;
  final double clicheDensity;
  final double dialogueRatio;
  final int checkedAtMs;
}

final class LocalFastProofreader {
  const LocalFastProofreader();

  static final _paragraphs = RegExp(r'[^\n]+');
  static final _sentenceEnds = RegExp(r'[。！？!?；;\r\n]+|\.(?!\d)');
  static final _trailingSentenceEnds = RegExp(r'[。！？!?；;.]+$');
  static final _repeatedPunctuation = RegExp(
    r'([，。、：；,:;])\1+|(?<!\.)\.\.(?!\.)',
  );
  static final _repeatedEnglishWord = RegExp(
    r'\b([a-z]+)\b[ \t]+\1\b',
    caseSensitive: false,
  );
  static const _quotePairs = {'“': '”', '「': '」', '『': '』', '"': '"'};
  static final _quotes = RegExp('[“”「」『』"]');
  static final _currentSceneExcerpt = RegExp(
    r'(?:^|；)current「(.*?)」(?=；recent-\d+「|$)',
    dotAll: true,
  );

  LocalProofreadReport check({
    required String sceneScopeId,
    required String documentText,
    List<String> recentSceneTexts = const [],
    List<StoryMemoryChunk> canonMemories = const [],
  }) {
    final findings = <LocalProofreadFinding>[];
    final contentHash = ReviewAnchor.hashDocument(documentText);

    void addFinding(
      LocalProofreadSource source,
      LocalProofreadSeverity severity,
      String title,
      String message, {
      String? checkId,
      int? start,
      int? end,
    }) {
      final id = '${source.name}.${checkId ?? findings.length}';
      findings.add(
        LocalProofreadFinding(
          id: id,
          source: source,
          severity: severity,
          title: title,
          message: message,
          anchor: start == null
              ? null
              : ReviewAnchor.fromSelection(
                  id: id,
                  sceneScopeId: sceneScopeId,
                  documentText: documentText,
                  startOffset: start,
                  endOffset: end!,
                  sourceVersionHash: contentHash,
                ),
        ),
      );
    }

    void addCliche(AiClicheFinding finding, [int? start, int? end]) =>
        addFinding(
          LocalProofreadSource.cliche,
          LocalProofreadSeverity.warning,
          finding.kind.label,
          finding.context,
          start: start,
          end: end,
        );

    final detector = AiClicheDetector();
    final cliches = detector.detect(documentText);
    for (final finding in cliches.findings) {
      if (_isParagraphFinding(finding)) continue;
      addCliche(
        finding,
        finding.position,
        finding.position + finding.matched.length,
      );
    }

    final shortRunStarts = {
      for (final finding in cliches.findings)
        if (finding.kind == AiClicheKind.shortSentenceRun)
          finding.matched.split('→').first,
    };
    final repeatedAdjectives = {
      for (final finding in cliches.findings)
        if (finding.kind == AiClicheKind.repeatedAdjective)
          (finding.matched, finding.position),
    };
    if (shortRunStarts.isNotEmpty || repeatedAdjectives.isNotEmpty) {
      for (final paragraph in _paragraphs.allMatches(documentText)) {
        final text = paragraph.group(0)!;
        if (!shortRunStarts.any(text.contains) &&
            !repeatedAdjectives.any(
              (adjective) =>
                  adjective.$2 < text.length &&
                  text.startsWith(adjective.$1, adjective.$2),
            )) {
          continue;
        }
        final paragraphFindings = text == documentText
            ? cliches.findings
            : detector.detect(text).findings;
        for (final finding in paragraphFindings.where(_isParagraphFinding)) {
          if (finding.kind == AiClicheKind.repeatedAdjective) {
            final start = paragraph.start + finding.position;
            addCliche(finding, start, start + finding.matched.length);
          } else {
            final pattern = RegExp.escape(
              finding.matched,
            ).replaceAll('→', r'(?:→|[\s\u0085]*(?:[。！？…；][\s\u0085]*)+)');
            final match = RegExp(pattern).firstMatch(text);
            if (match == null) {
              addCliche(finding);
            } else {
              addCliche(
                finding,
                paragraph.start + match.start,
                paragraph.start + match.end,
              );
            }
          }
        }
      }
    }

    if (recentSceneTexts.isNotEmpty) {
      final crossScene = detector.detectAcrossScenes({
        for (final (index, text) in recentSceneTexts.indexed)
          'recent-$index': text,
        'current': documentText,
      });
      for (final finding in crossScene.findings) {
        if (finding.position != -1 ||
            (finding.kind != AiClicheKind.crossSceneTemplate &&
                finding.kind != AiClicheKind.crossSceneRepeatedFragment)) {
          continue;
        }
        final excerpt = _currentSceneExcerpt
            .firstMatch(finding.context)
            ?.group(1);
        if (excerpt == null || excerpt.isEmpty) continue;
        final start = documentText.indexOf(excerpt);
        if (start < 0) {
          addCliche(finding);
        } else {
          addCliche(finding, start, start + excerpt.length);
        }
      }
    }

    final hardGates = [
      (
        id: 'dialogueRatio',
        title: '对话占比',
        severity: LocalProofreadSeverity.warning,
        message: sceneDialogueRatioViolationText(documentText),
      ),
      (
        id: 'proseTruncation',
        title: '正文完整性',
        severity: LocalProofreadSeverity.error,
        message: sceneProseTruncationViolationText(documentText),
      ),
      (
        id: 'physicalContinuity',
        title: '物理连续性',
        severity: LocalProofreadSeverity.error,
        message: scenePhysicalContinuityViolationText(documentText),
      ),
    ];
    for (final gate in hardGates) {
      if (gate.message case final message?) {
        addFinding(
          LocalProofreadSource.hardGate,
          gate.severity,
          gate.title,
          message,
          checkId: gate.id,
        );
      }
    }

    final canon = [
      for (final memory in canonMemories)
        if (memory.tier == MemoryTier.canon)
          StoryMemoryChunk(
            id: memory.id,
            projectId: memory.projectId,
            scopeId: memory.scopeId,
            kind: memory.kind,
            tier: memory.tier,
            content: memory.content.trimRight().replaceFirst(
              _trailingSentenceEnds,
              '',
            ),
          ),
    ];
    if (canon.isNotEmpty) {
      for (final sentence in _sentences(documentText)) {
        final write = ProposedWrite(
          tier: MemoryTier.scene,
          content: sentence.text,
        );
        for (final issue in const CanonKeeper().checkConsistency(
          write,
          canon,
        )) {
          addFinding(
            LocalProofreadSource.canon,
            LocalProofreadSeverity.error,
            '设定冲突',
            issue,
            start: sentence.start,
            end: sentence.start + sentence.text.length,
          );
        }
      }
    }

    final openQuotes = <(String, int)>[];
    for (final match in _quotes.allMatches(documentText)) {
      final quote = match.group(0)!;
      if (quote == '"' && _isEscaped(documentText, match.start)) continue;
      if (openQuotes.isNotEmpty && _quotePairs[openQuotes.last.$1] == quote) {
        openQuotes.removeLast();
      } else if (_quotePairs.containsKey(quote)) {
        openQuotes.add((quote, match.start));
      } else {
        addFinding(
          LocalProofreadSource.punctuation,
          LocalProofreadSeverity.error,
          '引号不匹配',
          '找不到与 $quote 配对的开引号。',
          start: match.start,
          end: match.end,
        );
      }
    }
    for (final (quote, offset) in openQuotes) {
      addFinding(
        LocalProofreadSource.punctuation,
        LocalProofreadSeverity.error,
        '引号未闭合',
        '$quote 缺少闭引号 ${_quotePairs[quote]}。',
        start: offset,
        end: offset + quote.length,
      );
    }
    for (final match in _repeatedPunctuation.allMatches(documentText)) {
      addFinding(
        LocalProofreadSource.punctuation,
        LocalProofreadSeverity.warning,
        '重复标点',
        '检查连续标点 ${match.group(0)}。',
        start: match.start,
        end: match.end,
      );
    }
    for (final match in _repeatedEnglishWord.allMatches(documentText)) {
      addFinding(
        LocalProofreadSource.punctuation,
        LocalProofreadSeverity.info,
        '重复单词',
        '检查连续出现的单词 ${match.group(1)}。',
        start: match.start,
        end: match.end,
      );
    }

    return LocalProofreadReport(
      findings: List.unmodifiable(findings),
      clicheDensity: cliches.clicheDensity,
      dialogueRatio: sceneDialogueRatioStats(documentText).ratio,
      checkedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  static bool _isParagraphFinding(AiClicheFinding finding) =>
      finding.kind == AiClicheKind.repeatedAdjective ||
      finding.kind == AiClicheKind.shortSentenceRun;

  static bool _isEscaped(String text, int offset) {
    var start = offset;
    while (start > 0 && text.codeUnitAt(start - 1) == 0x5c) {
      start--;
    }
    return (offset - start).isOdd;
  }

  static Iterable<({String text, int start})> _sentences(String text) sync* {
    var start = 0;
    for (final end in [
      ..._sentenceEnds
          .allMatches(text)
          .map((match) => (match.start, match.end)),
      (text.length, text.length),
    ]) {
      final sentence = text.substring(start, end.$1);
      final trimmed = sentence.trimLeft();
      if (trimmed.isNotEmpty) {
        yield (
          text: trimmed.trimRight(),
          start: start + sentence.length - trimmed.length,
        );
      }
      start = end.$2;
    }
  }
}

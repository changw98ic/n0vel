import '../../story_generation/data/ai_cliche_detector.dart';
import '../../story_generation/data/canon_keeper.dart';
import '../../story_generation/data/scene_hard_gates.dart';
import '../../story_generation/domain/contracts/memory_policy.dart';
import '../../story_generation/domain/contracts/memory_writeback_gate.dart'
    show ProposedWrite;
import '../../story_generation/domain/memory_models.dart';
import 'dialogue_parser.dart';
import 'review_anchor.dart';

enum LocalProofreadSeverity { error, warning, info }

enum LocalProofreadSource {
  cliche,
  hardGate,
  canon,
  punctuation,
  dialogue,
  typo,
  collocation,
}

enum LocalProofreadCategory {
  repetition('重复'),
  typo('错别字'),
  collocation('中文搭配'),
  characterVoice('人物口吻'),
  actionLogic('动作逻辑'),
  punctuation('标点格式'),
  continuity('设定冲突'),
  structure('结构完整性'),
  style('用词与节奏');

  const LocalProofreadCategory(this.label);

  final String label;
}

final class LocalProofreadFinding {
  const LocalProofreadFinding({
    required this.id,
    required this.source,
    required this.category,
    required this.severity,
    required this.title,
    required this.message,
    this.anchor,
  });

  final String id;
  final LocalProofreadSource source;
  final LocalProofreadCategory category;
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
  static final _daiUsage = RegExp(r'带着(眼镜|帽子|口罩|手套|围巾|耳机|面具)');
  static const _quotePairs = {'“': '”', '「': '」', '『': '』', '"': '"'};
  static final _quotes = RegExp('[“”「」『』"]');
  static final _currentSceneExcerpt = RegExp(
    r'(?:^|；)current「(.*?)」(?=；recent-\d+「|$)',
    dotAll: true,
  );

  // Conservative common misspellings in simplified Chinese. Each entry only
  // flags a likely typo for author review; it never blocks editing or scoring.
  static const _typoReplacements = <({String wrong, String right})>[
    (wrong: '自已', right: '自己'),
    (wrong: '好象', right: '好像'),
    (wrong: '做为', right: '作为'),
    (wrong: '按装', right: '安装'),
    (wrong: '既使', right: '即使'),
    (wrong: '迫不急待', right: '迫不及待'),
    (wrong: '烂竽充数', right: '滥竽充数'),
    (wrong: '不径而走', right: '不胫而走'),
    (wrong: '再所难免', right: '在所难免'),
    (wrong: '走头无路', right: '走投无路'),
    (wrong: '谈笑风声', right: '谈笑风生'),
    (wrong: '甘败下风', right: '甘拜下风'),
    (wrong: '一股作气', right: '一鼓作气'),
    (wrong: '默守成规', right: '墨守成规'),
    (wrong: '声名狼籍', right: '声名狼藉'),
    (wrong: '穿流不息', right: '川流不息'),
    (wrong: '变本加利', right: '变本加厉'),
    (wrong: '兴高彩烈', right: '兴高采烈'),
    (wrong: '无精打彩', right: '无精打采'),
    (wrong: '别出新裁', right: '别出心裁'),
    (wrong: '心心相映', right: '心心相印'),
    (wrong: '一愁莫展', right: '一筹莫展'),
    (wrong: '明辩是非', right: '明辨是非'),
    (wrong: '针贬时弊', right: '针砭时弊'),
    (wrong: '灸手可热', right: '炙手可热'),
    (wrong: '金榜提名', right: '金榜题名'),
  ];

  static final _collocationChecks =
      <({String title, RegExp pattern, String message})>[
        (
          title: '约数重复',
          pattern: RegExp(r'大约[^，。！？；\n]{1,12}(?:左右|上下|余)'),
          message: '“大约”和后面的“左右/上下/余”都表示约数，删去其中一个更简洁。',
        ),
        (
          title: '范围重复',
          pattern: RegExp(r'(?:超过|至少)[^，。！？；\n]{1,12}以上'),
          message: '“超过/至少……”与“以上”范围重复，删去“以上”或改成明确界限。',
        ),
        (
          title: '句式杂糅',
          pattern: RegExp(r'原因是[^。！？\n]{1,30}造成的'),
          message: '“原因是……”与“造成的”结构重复，可删去“造成的”。',
        ),
        (
          title: '语义重复',
          pattern: RegExp(r'目的是为了'),
          message: '“目的”与“为了”语义重复，可删去“为了”。',
        ),
        (
          title: '成语误加',
          pattern: RegExp(r'忍俊不禁地笑'),
          message: '“忍俊不禁”已经包含笑的意思，可删去“地笑”。',
        ),
        (
          title: '成语赘余',
          pattern: RegExp(r'凯旋而归'),
          message: '“凯旋”已含归来之意，可改为“凯旋”。',
        ),
        (
          title: '否定重复',
          pattern: RegExp(r'(?:切忌|避免)不要'),
          message: '“切忌/避免”与“不要”重复，可删去“不要”。',
        ),
        (
          title: '搭配不当',
          pattern: RegExp(r'悬殊很大'),
          message: '“悬殊”已表示差别大，可改为“差距悬殊”或“差别很大”。',
        ),
      ];

  LocalProofreadReport check({
    required String sceneScopeId,
    required String documentText,
    List<String> recentSceneTexts = const [],
    List<StoryMemoryChunk> canonMemories = const [],
    Set<LocalProofreadCategory>? categories,
    List<String> characterNames = const [],
    List<DialogueSpeakerOverride> dialogueOverrides = const [],
  }) {
    final enabled = categories ?? LocalProofreadCategory.values.toSet();
    bool isEnabled(LocalProofreadCategory category) =>
        enabled.contains(category);
    final findings = <LocalProofreadFinding>[];
    final contentHash = ReviewAnchor.hashDocument(documentText);

    void addFinding(
      LocalProofreadSource source,
      LocalProofreadCategory category,
      LocalProofreadSeverity severity,
      String title,
      String message, {
      String? checkId,
      int? start,
      int? end,
    }) {
      final id = checkId != null
          ? '${source.name}.$checkId'
          : '${source.name}.${category.name}.${start ?? 'x'}-${end ?? 'x'}.${_slug(title)}';
      findings.add(
        LocalProofreadFinding(
          id: id,
          source: source,
          category: category,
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

    LocalProofreadCategory clicheCategory(AiClicheKind kind) {
      if (kind == AiClicheKind.selfRepeat ||
          kind == AiClicheKind.repeatedAdjective ||
          kind == AiClicheKind.crossSceneRepeatedFragment) {
        return LocalProofreadCategory.repetition;
      }
      return LocalProofreadCategory.style;
    }

    void addCliche(AiClicheFinding finding, [int? start, int? end]) {
      final category = clicheCategory(finding.kind);
      if (!isEnabled(category)) return;
      addFinding(
        LocalProofreadSource.cliche,
        category,
        LocalProofreadSeverity.warning,
        finding.kind.label,
        finding.context,
        start: start,
        end: end,
      );
    }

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

    if (isEnabled(LocalProofreadCategory.characterVoice) ||
        isEnabled(LocalProofreadCategory.repetition)) {
      const parser = DialogueParser();
      final segments = parser.parse(
        documentText,
        knownCharacterNames: characterNames,
        manualOverrides: dialogueOverrides,
      );
      for (final issue in parser.detectIssues(segments)) {
        final (category, title, message) = switch (issue.kind) {
          DialogueDiagnosticKind.repeatedLine => (
            LocalProofreadCategory.repetition,
            '对白重复',
            '对白与前文重复；若不是刻意复沓，可改写或删去。',
          ),
          DialogueDiagnosticKind.repeatedOpening => (
            LocalProofreadCategory.characterVoice,
            '对白开头重复',
            '近期对白使用了相同开头；请检查是否符合各人物口吻，或改写其中一句。',
          ),
          DialogueDiagnosticKind.excessiveLength => (
            LocalProofreadCategory.characterVoice,
            '单条对白过长',
            '单条对白超过 200 字；请检查是否符合该人物的说话习惯。',
          ),
        };
        if (!isEnabled(category)) continue;
        addFinding(
          LocalProofreadSource.dialogue,
          category,
          LocalProofreadSeverity.warning,
          title,
          message,
          start: issue.startOffset,
          end: issue.endOffset,
        );
      }
    }

    final hardGates = [
      (
        id: 'dialogueRatio',
        category: LocalProofreadCategory.structure,
        title: '对话占比',
        severity: LocalProofreadSeverity.warning,
        message: sceneDialogueRatioViolationText(documentText),
      ),
      (
        id: 'proseTruncation',
        category: LocalProofreadCategory.structure,
        title: '正文完整性',
        severity: LocalProofreadSeverity.error,
        message: sceneProseTruncationViolationText(documentText),
      ),
      (
        id: 'physicalContinuity',
        category: LocalProofreadCategory.actionLogic,
        title: '物理连续性',
        severity: LocalProofreadSeverity.error,
        message: scenePhysicalContinuityViolationText(documentText),
      ),
    ];
    for (final gate in hardGates) {
      if (!isEnabled(gate.category)) continue;
      if (gate.message case final message?) {
        addFinding(
          LocalProofreadSource.hardGate,
          gate.category,
          gate.severity,
          gate.title,
          message,
          checkId: gate.id,
        );
      }
    }

    if (isEnabled(LocalProofreadCategory.typo)) {
      for (final replacement in _typoReplacements) {
        for (
          var start = documentText.indexOf(replacement.wrong);
          start >= 0;
          start = documentText.indexOf(
            replacement.wrong,
            start + replacement.wrong.length,
          )
        ) {
          addFinding(
            LocalProofreadSource.typo,
            LocalProofreadCategory.typo,
            LocalProofreadSeverity.warning,
            '疑似错别字',
            '“${replacement.wrong}”可能是“${replacement.right}”的误写。',
            start: start,
            end: start + replacement.wrong.length,
          );
        }
      }
      for (final match in _daiUsage.allMatches(documentText)) {
        final noun = match.group(1)!;
        addFinding(
          LocalProofreadSource.typo,
          LocalProofreadCategory.typo,
          LocalProofreadSeverity.info,
          '疑似错别字',
          '“带着$noun”表示随身携带；如果是佩戴在身上，应写作“戴着$noun”。',
          start: match.start,
          end: match.start + 2,
        );
      }
    }

    if (isEnabled(LocalProofreadCategory.collocation)) {
      for (final check in _collocationChecks) {
        for (final match in check.pattern.allMatches(documentText)) {
          addFinding(
            LocalProofreadSource.collocation,
            LocalProofreadCategory.collocation,
            LocalProofreadSeverity.warning,
            check.title,
            check.message,
            start: match.start,
            end: match.end,
          );
        }
      }
    }

    if (isEnabled(LocalProofreadCategory.continuity)) {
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
              LocalProofreadCategory.continuity,
              LocalProofreadSeverity.error,
              '设定冲突',
              issue,
              start: sentence.start,
              end: sentence.start + sentence.text.length,
            );
          }
        }
      }
    }

    if (isEnabled(LocalProofreadCategory.punctuation)) {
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
            LocalProofreadCategory.punctuation,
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
          LocalProofreadCategory.punctuation,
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
          LocalProofreadCategory.punctuation,
          LocalProofreadSeverity.warning,
          '重复标点',
          '检查连续标点 ${match.group(0)}。',
          start: match.start,
          end: match.end,
        );
      }
    }
    if (isEnabled(LocalProofreadCategory.repetition)) {
      for (final match in _repeatedEnglishWord.allMatches(documentText)) {
        addFinding(
          LocalProofreadSource.punctuation,
          LocalProofreadCategory.repetition,
          LocalProofreadSeverity.info,
          '重复单词',
          '检查连续出现的单词 ${match.group(1)}。',
          start: match.start,
          end: match.end,
        );
      }
    }

    return LocalProofreadReport(
      findings: List.unmodifiable(findings),
      clicheDensity: cliches.clicheDensity,
      dialogueRatio: sceneDialogueRatioStats(documentText).ratio,
      checkedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  static String _slug(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), '_');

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

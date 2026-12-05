import '../../../domain/workspace_models.dart';

class CalibratedStyleMetrics {
  const CalibratedStyleMetrics({
    required this.charCount,
    required this.avgSentenceLength,
    required this.dialogueRatio,
    required this.avgParagraphLength,
    required this.pov,
    required this.sentenceLengthLabel,
    required this.dialogueRatioLabel,
    required this.pacingLabel,
  });

  final int charCount;
  final double avgSentenceLength;
  final double dialogueRatio;
  final double avgParagraphLength;
  final String pov;
  final String sentenceLengthLabel;
  final String dialogueRatioLabel;
  final String pacingLabel;

  Map<String, Object?> toProfileJson({
    required String name,
    String notes = '',
  }) {
    return <String, Object?>{
      'schema_version': '1.0',
      'name': name,
      'pov': pov,
      'sentence_length': sentenceLengthLabel,
      'dialogue_ratio': dialogueRatioLabel,
      'pacing': pacingLabel,
      'sample_chars': charCount,
      'avg_sentence_chars': double.parse(avgSentenceLength.toStringAsFixed(1)),
      'dialogue_percent': (dialogueRatio * 100).round(),
      'notes': notes,
    };
  }
}

CalibratedStyleMetrics analyzeProseStyle(String rawText) {
  final normalized = rawText.replaceAll('\r\n', '\n').trim();
  final compactChars = normalized.replaceAll(RegExp(r'\s+'), '');
  final charCount = compactChars.length;
  if (charCount == 0) {
    return const CalibratedStyleMetrics(
      charCount: 0,
      avgSentenceLength: 0,
      dialogueRatio: 0,
      avgParagraphLength: 0,
      pov: '第三人称限知',
      sentenceLengthLabel: '均衡',
      dialogueRatioLabel: '中',
      pacingLabel: '均衡',
    );
  }

  final sentences = normalized
      .split(RegExp(r'[。！？!?…\n]+'))
      .map((s) => s.replaceAll(RegExp(r'\s+'), ''))
      .where((s) => s.isNotEmpty)
      .toList();
  final avgSentenceLength = sentences.isEmpty
      ? charCount.toDouble()
      : sentences.fold<int>(0, (sum, s) => sum + s.length) / sentences.length;

  final dialoguePattern = RegExp(r'“[^”]*”|「[^」]*」|"[^"]*"');
  var dialogueChars = 0;
  for (final match in dialoguePattern.allMatches(normalized)) {
    dialogueChars += match.group(0)!.replaceAll(RegExp(r'\s+'), '').length;
  }
  final dialogueRatio = (dialogueChars / charCount).clamp(0.0, 1.0);

  final paragraphs = normalized
      .split(RegExp(r'\n+'))
      .map((p) => p.replaceAll(RegExp(r'\s+'), ''))
      .where((p) => p.isNotEmpty)
      .toList();
  final avgParagraphLength = paragraphs.isEmpty
      ? charCount.toDouble()
      : paragraphs.fold<int>(0, (sum, p) => sum + p.length) / paragraphs.length;

  final narrationOnly = normalized.replaceAll(dialoguePattern, '');
  final firstPersonCount = RegExp(r'我').allMatches(narrationOnly).length;
  final thirdPersonCount = RegExp(r'[他她]').allMatches(narrationOnly).length;
  final pov = firstPersonCount > thirdPersonCount && firstPersonCount >= 2
      ? '第一人称受限'
      : '第三人称限知';

  final sentenceLengthLabel = avgSentenceLength < 18
      ? '短句'
      : avgSentenceLength < 28
      ? '短中句'
      : avgSentenceLength < 40
      ? '均衡'
      : '中长句';

  final dialogueRatioLabel = dialogueRatio < 0.15
      ? '低'
      : dialogueRatio < 0.38
      ? '中'
      : '高';

  final pacingLabel = avgParagraphLength < 75
      ? '紧凑'
      : avgParagraphLength < 150
      ? '均衡'
      : '慢燃';

  return CalibratedStyleMetrics(
    charCount: charCount,
    avgSentenceLength: avgSentenceLength,
    dialogueRatio: dialogueRatio,
    avgParagraphLength: avgParagraphLength,
    pov: pov,
    sentenceLengthLabel: sentenceLengthLabel,
    dialogueRatioLabel: dialogueRatioLabel,
    pacingLabel: pacingLabel,
  );
}

StyleProfileRecord buildInitialStyleProfile({
  required String title,
  required String genre,
  required String summary,
}) {
  final cleanGenre = genre.trim();
  final isSuspense = RegExp(r'悬疑|推理|惊悚|刑侦|犯罪').hasMatch(cleanGenre);
  final isRomance = RegExp(r'言情|情感|都市|青春').hasMatch(cleanGenre);
  final isEpic = RegExp(r'玄幻|仙侠|奇幻|历史|科幻').hasMatch(cleanGenre);

  final sentenceLength = isSuspense
      ? '短中句'
      : isEpic
      ? '中长句'
      : '均衡';
  final dialogueRatio = isRomance ? '高' : '中';
  final pacing = isSuspense
      ? '紧凑'
      : isEpic
      ? '慢燃'
      : '均衡';
  final profileName = cleanGenre.isEmpty
      ? '《$title》初始文风'
      : '$cleanGenre · 初始文风';

  return StyleProfileRecord(
    id: 'style-initial-${DateTime.now().microsecondsSinceEpoch}',
    name: profileName,
    source: 'book_creation',
    jsonData: <String, Object?>{
      'schema_version': '1.0',
      'name': profileName,
      'pov': '第三人称限知',
      'sentence_length': sentenceLength,
      'dialogue_ratio': dialogueRatio,
      'pacing': pacing,
      'notes': summary.trim().isEmpty
          ? '创建作品时生成的初始文风，建议精校前几章后点击「从精校正文校准」。'
          : '依据开书方案生成，建议在精校正文后进一步校准。',
    },
  );
}

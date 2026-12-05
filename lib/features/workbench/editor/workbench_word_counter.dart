class ManuscriptWordStats {
  const ManuscriptWordStats({
    required this.effectiveWords,
    required this.nonWhitespaceChars,
    required this.totalChars,
    required this.paragraphCount,
  });

  final int effectiveWords;
  final int nonWhitespaceChars;
  final int totalChars;
  final int paragraphCount;
}

// Script properties cover supplementary Han and accented Latin. Restrict
// script matches to letters and numbers so shared CJK punctuation is skipped.
final _effectiveWords = RegExp(
  r'(?=[\p{L}\p{N}])[\p{Script=Han}\p{Script_Extensions=Hiragana}'
  r'\p{Script_Extensions=Katakana}\p{Script=Hangul}]'
  r'|(?:[0-9]|(?=\p{L})\p{Script=Latin}\p{M}*)+',
  unicode: true,
);
final _nonWhitespace = RegExp(r'[^\s\u0085]', unicode: true);
final _lineBreak = RegExp(r'\r\n|[\r\n\v\f\u0085\u2028\u2029]');

int countEffectiveWords(String text) => _effectiveWords.allMatches(text).length;

ManuscriptWordStats countEffectiveManuscriptWords(String text) {
  return ManuscriptWordStats(
    effectiveWords: countEffectiveWords(text),
    nonWhitespaceChars: _nonWhitespace.allMatches(text).length,
    totalChars: text.length,
    paragraphCount: text
        .split(_lineBreak)
        .where(_nonWhitespace.hasMatch)
        .length,
  );
}

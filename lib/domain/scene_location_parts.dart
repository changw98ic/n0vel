class SceneLocationParts {
  const SceneLocationParts({
    required this.rawLabel,
    required this.chapterLabel,
    required this.sceneLabel,
    required this.title,
  });

  final String rawLabel;
  final String chapterLabel;
  final String sceneLabel;
  final String title;

  static final RegExp _chapterNumberPattern = RegExp(
    r'第\s*([零〇○一二两三四五六七八九十百千万0-9]+)\s*[章回节]',
  );
  static final RegExp _sceneNumberPattern = RegExp(r'场景\s*0*(\d+)');

  int? get chapterNumber => parseSceneChapterNumber(
    _chapterNumberPattern.firstMatch(chapterLabel)?.group(1) ?? '',
  );

  int? get sceneNumber =>
      int.tryParse(_sceneNumberPattern.firstMatch(sceneLabel)?.group(1) ?? '');

  String get fullLabel {
    if (sceneLabel.isEmpty) {
      return chapterLabel;
    }
    return '$chapterLabel / $sceneLabel';
  }

  String get chapterLocation {
    if (title.isEmpty) {
      return chapterLabel;
    }
    return '$chapterLabel · $title';
  }

  static SceneLocationParts fromLocation(String location) {
    final trimmed = location.trim();
    if (trimmed.isEmpty) {
      return fromLabel('');
    }
    final parts = trimmed.split('·');
    final labelParts = fromLabel(parts.first);
    final title = parts.length < 2 ? '' : parts.sublist(1).join('·').trim();
    return SceneLocationParts(
      rawLabel: labelParts.rawLabel,
      chapterLabel: labelParts.chapterLabel,
      sceneLabel: labelParts.sceneLabel,
      title: title,
    );
  }

  static SceneLocationParts fromLabel(String label) {
    final trimmed = label.trim();
    if (trimmed.isEmpty) {
      return const SceneLocationParts(
        rawLabel: '',
        chapterLabel: '',
        sceneLabel: '',
        title: '',
      );
    }
    final slashIndex = trimmed.indexOf('/');
    if (slashIndex < 0) {
      return SceneLocationParts(
        rawLabel: trimmed,
        chapterLabel: trimmed,
        sceneLabel: '',
        title: '',
      );
    }
    final chapter = trimmed.substring(0, slashIndex).trim();
    final scene = trimmed.substring(slashIndex + 1).trim();
    return SceneLocationParts(
      rawLabel: trimmed,
      chapterLabel: chapter.isEmpty ? trimmed : chapter,
      sceneLabel: scene,
      title: '',
    );
  }

  static int? firstSceneNumberIn(String text) =>
      int.tryParse(_sceneNumberPattern.firstMatch(text)?.group(1) ?? '');
}

const Map<String, int> _sceneNumberDigits = <String, int>{
  '零': 0,
  '〇': 0,
  '○': 0,
  '一': 1,
  '二': 2,
  '两': 2,
  '三': 3,
  '四': 4,
  '五': 5,
  '六': 6,
  '七': 7,
  '八': 8,
  '九': 9,
};

const Map<String, int> _sceneNumberUnits = <String, int>{
  '十': 10,
  '百': 100,
  '千': 1000,
};

int? parseSceneChapterNumber(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final direct = int.tryParse(trimmed);
  if (direct != null) return direct;
  var total = 0;
  var section = 0;
  var current = 0;
  for (final rune in trimmed.runes) {
    final char = String.fromCharCode(rune);
    final digit = _sceneNumberDigits[char];
    if (digit != null) {
      current = current * 10 + digit;
      continue;
    }
    final unit = _sceneNumberUnits[char];
    if (unit != null) {
      final factor = current == 0 ? 1 : current;
      section += factor * unit;
      current = 0;
      continue;
    }
    if (char == '万') {
      final sectionValue = section + current;
      total += (sectionValue == 0 ? 1 : sectionValue) * 10000;
      section = 0;
      current = 0;
      continue;
    }
    return null;
  }
  return total + section + current;
}

String formatSceneChapterLabel(int chapterNumber, {String? sceneLabel}) {
  final trimmedScene = sceneLabel?.trim() ?? '';
  final resolvedScene = trimmedScene.isEmpty ? '场景 01' : trimmedScene;
  return '第 $chapterNumber 章 / $resolvedScene';
}

final RegExp _titleChapterPattern = RegExp(
  r'^第\s*([零〇○一二两三四五六七八九十百千万0-9]+)\s*[章回节]',
);
final RegExp _titleEnglishChapterPattern = RegExp(
  r'^chapter\s*([0-9]+)',
  caseSensitive: false,
);

int? sceneChapterNumberFromTitle(String title) {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return null;
  final chapterMatch = _titleChapterPattern.firstMatch(trimmed);
  if (chapterMatch != null) {
    return parseSceneChapterNumber(chapterMatch.group(1) ?? '');
  }
  final englishMatch = _titleEnglishChapterPattern.firstMatch(trimmed);
  if (englishMatch != null) {
    return int.tryParse(englishMatch.group(1) ?? '');
  }
  return null;
}

final RegExp _sceneVolumeTitlePattern = RegExp(
  r'^(?:第[ \t　]*[零〇○一二两三四五六七八九十百千万0-9]+[ \t　]*卷|'
  r'卷(?:[ \t　]*[零〇○一二两三四五六七八九十百千万0-9]+)?'
  r'(?=$|[ \t　·:：\-_.（(])|'
  r'(?:volume|vol\.?)[ \t　]*(?:[0-9]+|[ivxlcdm]+)'
  r'(?=$|[ \t　·:：\-_.（(]))',
  caseSensitive: false,
);

bool looksLikeSceneVolumeTitle(String value) =>
    _sceneVolumeTitlePattern.hasMatch(value.trim());

final RegExp _sceneChapterLabelPattern = RegExp(
  r'^(?:第\s*[零〇○一二两三四五六七八九十百千万0-9]+\s*[章回节卷]|'
  r'chapter\s*[0-9]+)',
  caseSensitive: false,
);

bool looksLikeSceneChapterLabel(String value) =>
    _sceneChapterLabelPattern.hasMatch(value.trim());

({String volumeTitle, String chapterLabel}) splitSceneVolumeFromChapterLabel(
  String raw,
) {
  final trimmed = raw.trim();
  final separator = RegExp(r'[·•]').firstMatch(trimmed);
  if (separator != null && separator.start > 0) {
    final volume = trimmed.substring(0, separator.start).trim();
    final chapter = trimmed.substring(separator.end).trim();
    if (volume.isNotEmpty &&
        chapter.isNotEmpty &&
        looksLikeSceneVolumeTitle(volume) &&
        looksLikeSceneChapterLabel(chapter)) {
      return (volumeTitle: volume, chapterLabel: chapter);
    }
  }
  return (volumeTitle: '', chapterLabel: trimmed);
}

String _normalizeVolumeNamePart(String value) =>
    value.replaceAll(RegExp(r'[\s　]+'), '').toLowerCase();

String sceneVolumeKey(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final chapterVolume = RegExp(
    r'^第\s*([零〇○一二两三四五六七八九十百千万0-9]+)\s*卷\s*(.*)$',
  ).firstMatch(trimmed);
  if (chapterVolume != null) {
    final number = parseSceneChapterNumber(chapterVolume.group(1) ?? '');
    if (number != null) {
      return '第$number卷:${_normalizeVolumeNamePart(chapterVolume.group(2) ?? '')}';
    }
  }
  final juanVolume = RegExp(
    r'^卷\s*([零〇○一二两三四五六七八九十百千万0-9]+)\s*(.*)$',
  ).firstMatch(trimmed);
  if (juanVolume != null) {
    final number = parseSceneChapterNumber(juanVolume.group(1) ?? '');
    if (number != null) {
      return '第$number卷:${_normalizeVolumeNamePart(juanVolume.group(2) ?? '')}';
    }
  }
  final englishVolume = RegExp(
    r'^(?:volume|vol\.?)\s*([0-9]+|[ivxlcdm]+)(?=$|[\s　·:：\-_.（(])(.*)$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (englishVolume != null) {
    final rawNumber = englishVolume.group(1) ?? '';
    final number = int.tryParse(rawNumber) ?? _parseRomanNumeral(rawNumber);
    if (number != null && number > 0) {
      return '第$number卷:${_normalizeVolumeNamePart(englishVolume.group(2) ?? '')}';
    }
  }
  return _normalizeVolumeNamePart(trimmed);
}

int? _parseRomanNumeral(String raw) {
  final input = raw.trim().toLowerCase();
  if (input.isEmpty) return null;
  if (!RegExp(
    r'^m{0,3}(cm|cd|d?c{0,3})(xc|xl|l?x{0,3})(ix|iv|v?i{0,3})$',
  ).hasMatch(input)) {
    return null;
  }
  const values = <String, int>{
    'i': 1,
    'v': 5,
    'x': 10,
    'l': 50,
    'c': 100,
    'd': 500,
    'm': 1000,
  };
  var total = 0;
  var previous = 0;
  for (var index = input.length - 1; index >= 0; index--) {
    final value = values[input[index]]!;
    if (value < previous) {
      total -= value;
    } else {
      total += value;
      previous = value;
    }
  }
  return total <= 0 ? null : total;
}

String _compactSceneLabelPart(String value) =>
    value.replaceAll(RegExp(r'[\s　]+'), '').toLowerCase();

String _sceneChapterPartKey(String chapter) {
  final compact = _compactSceneLabelPart(chapter);
  final chinese = RegExp(
    r'^第([零〇○一二两三四五六七八九十百千万0-9]+)[章回节卷](.*)$',
  ).firstMatch(compact);
  if (chinese != null) {
    final number = parseSceneChapterNumber(chinese.group(1) ?? '');
    if (number != null) {
      return '第$number章:${chinese.group(2) ?? ''}';
    }
  }
  final english = RegExp(r'^chapter(\d+)(.*)$').firstMatch(compact);
  if (english != null) {
    final number = int.tryParse(english.group(1) ?? '');
    if (number != null) {
      return '第$number章:${english.group(2) ?? ''}';
    }
  }
  return compact;
}

String sceneChapterLabelKey(String label) {
  final trimmed = label.trim();
  if (trimmed.isEmpty) return '';
  final split = splitSceneVolumeFromChapterLabel(trimmed);
  final effectiveLabel = split.volumeTitle.isNotEmpty
      ? split.chapterLabel
      : trimmed;
  final parts = SceneLocationParts.fromLabel(effectiveLabel);
  final chapterKey = _sceneChapterPartKey(parts.chapterLabel);
  final sceneNumber = parts.sceneNumber;
  final sceneKey = parts.sceneLabel.isEmpty
      ? ''
      : (sceneNumber != null
            ? '场景$sceneNumber'
            : _compactSceneLabelPart(parts.sceneLabel));
  return '$chapterKey|$sceneKey';
}

String chapterLocationLabel(String location) {
  return SceneLocationParts.fromLocation(location).chapterLocation;
}

String chapterLabelOnly(String label) {
  return SceneLocationParts.fromLabel(label).chapterLabel;
}

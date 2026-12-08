import 'dart:io';

import '../../../app/state/app_draft_store.dart';
import '../../../app/state/app_workspace_store.dart';
import 'local_file_picker.dart';

enum ImportedDocumentRole {
  manuscript('正文'),
  outline('大纲'),
  detailedOutline('细纲'),
  characterSetting('人物设定'),
  worldSetting('设定资料'),
  ignore('暂不导入');

  const ImportedDocumentRole(this.label);

  final String label;
}

class ParsedChapter {
  const ParsedChapter({required this.title, required this.body});

  final String title;
  final String body;
}

class ImportedDocumentItem {
  const ImportedDocumentItem({
    required this.sourceName,
    required this.content,
    required this.role,
    ParsedChapter? exportedChapter,
  }) : _exportedChapter = exportedChapter;

  final String sourceName;
  final String content;
  final ImportedDocumentRole role;
  final ParsedChapter? _exportedChapter;

  int get charCount => content.replaceAll(RegExp(r'\s+'), '').length;

  List<ParsedChapter> get chapters {
    if (role != ImportedDocumentRole.manuscript) return const [];
    if (_exportedChapter case final chapter?) return [chapter];
    return splitManuscriptChapters(
      content,
      fallbackTitle: _stripExtension(sourceName),
    );
  }

  ImportedDocumentItem copyWith({ImportedDocumentRole? role}) {
    return ImportedDocumentItem(
      sourceName: sourceName,
      content: content,
      role: role ?? this.role,
      exportedChapter: _exportedChapter,
    );
  }
}

class ExternalImportPlan {
  const ExternalImportPlan({
    required this.bookTitle,
    required this.items,
    this.unreadableFiles = const [],
  });

  final String bookTitle;
  final List<ImportedDocumentItem> items;
  final List<String> unreadableFiles;

  int get chapterCount => items
      .where((item) => item.role == ImportedDocumentRole.manuscript)
      .fold<int>(0, (sum, item) => sum + item.chapters.length);

  int get outlineCount => items
      .where(
        (item) =>
            item.role == ImportedDocumentRole.outline ||
            item.role == ImportedDocumentRole.detailedOutline,
      )
      .length;

  int get characterCount => items
      .where((item) => item.role == ImportedDocumentRole.characterSetting)
      .length;

  int get worldSettingCount => items
      .where((item) => item.role == ImportedDocumentRole.worldSetting)
      .length;
}

class ExternalImportResult {
  const ExternalImportResult({
    required this.project,
    required this.chapterCount,
    required this.characterCount,
    required this.worldNodeCount,
  });

  final ProjectRecord project;
  final int chapterCount;
  final int characterCount;
  final int worldNodeCount;
}

final _chapterFileStemPattern = RegExp(
  r'^(?:第[一二三四五六七八九十百千万零〇0-9]+[章回节卷]|Chapter\s+\d+)',
  caseSensitive: false,
);
final _characterNamePattern = RegExp(
  r'(人物卡|角色卡|人物|角色|人设|cast|character)',
  caseSensitive: false,
);
final _worldNamePattern = RegExp(
  r'(世界观|设定|势力|地点|规则|资料|背景|world|lore|setting)',
  caseSensitive: false,
);
final _detailedOutlineNamePattern = RegExp(
  r'(细纲|分场|节拍|剧情线|beat|scene)',
  caseSensitive: false,
);
final _outlineNamePattern = RegExp(
  r'(大纲|总纲|卷纲|提纲|梗概|作品信息|书籍信息|作品简介|简介|outline|readme)',
  caseSensitive: false,
);
final _yamlFrontmatterPattern = RegExp(
  r'^---[ \t]*\n[\s\S]*?\n---[ \t]*(?:\n|$)',
);
final _exportedChapterHeading = RegExp(r'^# ([^\r\n]+)\n(?:\n|$)');
final _blankBoundaryLines = RegExp(r'^(?:[ \t]*\n)+|(?:\n[ \t]*)+$');
final _chapterUnderscorePattern = RegExp(
  r'^(第[一二三四五六七八九十百千万零〇0-9]+[章回节卷])[_\-]+',
);
final _numericPrefixPattern = RegExp(r'^\d+[_\-]+');
final _subSectionHeadingPattern = RegExp(r'^####\s+(.+?)\s*$');
final _structuredFieldLinePattern = RegExp(
  r'^(?:[-*]\s+|\*\*)(定位|角色|核心需求|备注|引用摘要|分类|类型|地点|位置|详情|附属信息|规则摘要|规则)(?:\*\*)?\s*[:：]\s*(.*)$',
);
final _outlineGenreLinePattern = RegExp(
  r'^(?:[-*]\s+|\*\*)(?:题材|类型)(?:\*\*)?\s*[:：]\s*(.+)$',
  multiLine: true,
);
final _markdownZipChapterCatalog = RegExp(
  r'^##[ \t]+章节目录[ \t]*\r?$(?:\n(?!#{1,2}[ \t])[^\n]*)*',
  multiLine: true,
);

String stripMarkdownZipChapterCatalog(String outline) =>
    outline.replaceAll(_markdownZipChapterCatalog, '').trim();

String _outlineSynopsis(String outline) {
  final synopsis = stripMarkdownZipChapterCatalog(outline);
  if (synopsis == outline) return outline;
  return synopsis
      .replaceFirst(RegExp(r'^# [^\r\n]+(?:\r?\n|$)'), '')
      .trimLeft()
      .replaceFirst(RegExp(r'^- 题材：[^\r\n]+(?:\r?\n|$)'), '')
      .trim();
}

bool _isInManuscriptDirectory(String fullPath) {
  final normalized = fullPath.replaceAll('\\', '/');
  return normalized.contains('/正文/') || normalized.contains('/chapters/');
}

bool _isExportedChapter(File file, String name) {
  final directory = file.parent.absolute;
  final folder = directory.uri.pathSegments
      .where((part) => part.isNotEmpty)
      .lastOrNull;
  final stem = _stripExtension(name);
  return folder == '正文' &&
      (_chapterUnderscorePattern.hasMatch(name) ||
          _numericPrefixPattern.hasMatch(name) ||
          _chapterFileStemPattern.hasMatch(stem)) &&
      File.fromUri(directory.parent.uri.resolve('大纲.md')).existsSync();
}

ImportedDocumentRole inferDocumentRole(
  String fileName,
  String content, {
  String? fullPath,
}) {
  if (fullPath != null && _isInManuscriptDirectory(fullPath)) {
    return ImportedDocumentRole.manuscript;
  }
  final stem = _stripExtension(fileName);
  if (_chapterFileStemPattern.hasMatch(stem)) {
    return ImportedDocumentRole.manuscript;
  }
  if (_characterNamePattern.hasMatch(stem)) {
    return ImportedDocumentRole.characterSetting;
  }
  if (_worldNamePattern.hasMatch(stem)) {
    return ImportedDocumentRole.worldSetting;
  }
  if (_detailedOutlineNamePattern.hasMatch(stem)) {
    return ImportedDocumentRole.detailedOutline;
  }
  if (_outlineNamePattern.hasMatch(stem)) {
    return ImportedDocumentRole.outline;
  }
  return ImportedDocumentRole.manuscript;
}

final _standardSectionHeader = RegExp(
  r'^##[ \t]*(大纲|细纲|角色|人物|世界观|设定资料|正文)[ \t]*$',
  multiLine: true,
);

List<ImportedDocumentItem>? _trySplitStandardSections(
  String fileName,
  String content,
) {
  final matches = _standardSectionHeader.allMatches(content).toList();
  if (matches.length < 2) return null;
  final items = <ImportedDocumentItem>[];
  for (var i = 0; i < matches.length; i++) {
    final heading = matches[i].group(1)!.trim();
    final start = matches[i].end;
    final end = i + 1 < matches.length ? matches[i + 1].start : content.length;
    final body = content.substring(start, end);
    if (body.trim().isEmpty) continue;
    final role = switch (heading) {
      '大纲' => ImportedDocumentRole.outline,
      '细纲' => ImportedDocumentRole.detailedOutline,
      '角色' || '人物' => ImportedDocumentRole.characterSetting,
      '世界观' || '设定资料' => ImportedDocumentRole.worldSetting,
      _ => ImportedDocumentRole.manuscript,
    };
    items.add(
      ImportedDocumentItem(
        sourceName: '$fileName · $heading',
        content: role == ImportedDocumentRole.manuscript
            ? body.replaceAll(_blankBoundaryLines, '')
            : body.trim(),
        role: role,
      ),
    );
  }
  return items.isEmpty ? null : items;
}

Future<ExternalImportPlan> prepareExternalImportFromPaths(
  List<String> rawPaths, {
  String? suggestedTitle,
}) async {
  final collected = collectImportFilesSync(rawPaths);
  try {
    final resolvedSuggested =
        suggestedTitle ??
        _inferSuggestedTitleFromExtracted(collected) ??
        _inferSuggestedTitle(rawPaths);
    return await prepareExternalImportFromFiles(
      collected.files,
      suggestedTitle: resolvedSuggested,
      unreadableFiles: collected.unreadableFiles,
    );
  } finally {
    collected.cleanup();
  }
}

String? _inferSuggestedTitleFromExtracted(CollectedImportFiles collected) {
  if (collected.tempDirectories.length != 1) return null;
  final root = collected.tempDirectories.first;
  final topDirs = root
      .listSync(followLinks: false)
      .whereType<Directory>()
      .where((d) => !d.path.split('/').last.startsWith('__MACOSX'))
      .where((d) => !d.path.split('/').last.startsWith('.'))
      .toList();
  if (topDirs.length != 1) return null;
  final name = topDirs.first.uri.pathSegments.where((s) => s.isNotEmpty).last;
  return _cleanBookTitle(name);
}

String _cleanBookTitle(String raw) {
  var title = raw.trim();
  if (title.endsWith('-导出')) {
    title = title.substring(0, title.length - 3);
  }
  if (title.startsWith('正文_')) {
    title = title.substring(3);
  }
  return title.replaceAll('_', ' ').trim();
}

String? _inferSuggestedTitle(List<String> rawPaths) {
  if (rawPaths.length != 1) return null;
  final single = rawPaths.first.trim();
  if (single.isEmpty) return null;
  final type = FileSystemEntity.typeSync(single);
  if (type == FileSystemEntityType.directory) {
    final segments = Directory(
      single,
    ).uri.pathSegments.where((s) => s.isNotEmpty).toList();
    return segments.isEmpty ? null : segments.last;
  }
  if (type == FileSystemEntityType.file) {
    final segments = File(
      single,
    ).uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return null;
    final stem = _stripExtension(segments.last);
    return stem.endsWith('-导出') ? stem.substring(0, stem.length - 3) : stem;
  }
  return null;
}

Future<ExternalImportPlan> prepareExternalImportFromFiles(
  List<File> files, {
  String? suggestedTitle,
  List<String> unreadableFiles = const [],
}) async {
  final items = <ImportedDocumentItem>[];
  for (final file in files) {
    final rawContent = file.readAsStringSync();
    final name = file.uri.pathSegments.isEmpty
        ? file.path
        : file.uri.pathSegments.last;
    final exportedHeading = _isExportedChapter(file, name)
        ? _exportedChapterHeading.firstMatch(rawContent)
        : null;
    if (exportedHeading case final heading?) {
      items.add(
        ImportedDocumentItem(
          sourceName: name,
          content: rawContent,
          role: ImportedDocumentRole.manuscript,
          exportedChapter: ParsedChapter(
            title: heading.group(1)!.trim(),
            body: rawContent.substring(heading.end),
          ),
        ),
      );
      continue;
    }
    final content = rawContent
        .replaceAll('\r\n', '\n')
        .replaceAll(_blankBoundaryLines, '')
        .replaceFirst(_yamlFrontmatterPattern, '');
    if (content.trim().isEmpty) continue;
    final split = _trySplitStandardSections(name, content);
    if (split != null) {
      items.addAll(split);
    } else {
      items.add(
        ImportedDocumentItem(
          sourceName: name,
          content: content,
          role: inferDocumentRole(name, content, fullPath: file.path),
        ),
      );
    }
  }
  final resolvedTitle = suggestedTitle?.trim().isNotEmpty == true
      ? suggestedTitle!.trim()
      : files.isNotEmpty
      ? _stripExtension(
          files.first.uri.pathSegments.isEmpty
              ? files.first.path
              : files.first.uri.pathSegments.last,
        )
      : '导入作品';
  return ExternalImportPlan(
    bookTitle: resolvedTitle,
    items: items,
    unreadableFiles: unreadableFiles,
  );
}

final _chapterHeadingLine = RegExp(
  r'^(?:#{1,3}[ \t]+)?(第[一二三四五六七八九十百千万零〇0-9]+[章回节卷](?:(?:[ \t\u3000]+|[:：·—\-_]+)[^\n。！？；，]{0,36})?|Chapter[ \t]+\d+(?:[ \t:.\-]+[^\n]{0,40})?)$',
  multiLine: true,
  caseSensitive: false,
);

List<ParsedChapter> splitManuscriptChapters(
  String content, {
  required String fallbackTitle,
}) {
  final normalized = content
      .replaceAll('\r\n', '\n')
      .replaceAll(_blankBoundaryLines, '');
  if (normalized.trim().isEmpty) return const <ParsedChapter>[];
  final matches = _chapterHeadingLine.allMatches(normalized).toList();
  if (matches.isEmpty) {
    final h1Match = RegExp(
      r'^#[ \t]+([^\n]+)(?:\n([\s\S]*))?$',
    ).firstMatch(normalized);
    if (h1Match != null) {
      return [
        ParsedChapter(
          title: h1Match.group(1)!.trim(),
          body: (h1Match.group(2) ?? '').replaceAll(_blankBoundaryLines, ''),
        ),
      ];
    }
    return [
      ParsedChapter(
        title: fallbackTitle
            .replaceFirst(_numericPrefixPattern, '')
            .replaceFirstMapped(
              _chapterUnderscorePattern,
              (m) => '${m.group(1)} ',
            ),
        body: normalized,
      ),
    ];
  }
  final chapters = <ParsedChapter>[];
  final prefix = normalized
      .substring(0, matches.first.start)
      .replaceAll(_blankBoundaryLines, '');
  if (prefix.trim().isNotEmpty) {
    chapters.add(ParsedChapter(title: '序言', body: prefix));
  }
  for (var i = 0; i < matches.length; i++) {
    final title = matches[i].group(1)!.trim();
    final bodyStart = matches[i].end;
    final bodyEnd = i + 1 < matches.length
        ? matches[i + 1].start
        : normalized.length;
    final body = normalized
        .substring(bodyStart, bodyEnd)
        .replaceAll(_blankBoundaryLines, '');
    chapters.add(ParsedChapter(title: title, body: body));
  }
  return chapters;
}

typedef ParsedCharacterEntry = ({
  String name,
  String summary,
  String role,
  String need,
  String note,
  String referenceSummary,
});

typedef ParsedWorldEntry = ({
  String title,
  String summary,
  String type,
  String location,
  String detail,
  String ruleSummary,
  String referenceSummary,
});

({String summary, Map<String, String> fields}) _parseStructuredBlock(
  String rawBody,
) {
  final normalized = rawBody.replaceAll('\r\n', '\n');
  final lines = normalized.split('\n');
  final fields = <String, String>{};
  final sectionLines = <String, List<String>>{};
  final summaryLines = <String>[];
  String? currentSection;

  for (final line in lines) {
    final sectionMatch = _subSectionHeadingPattern.firstMatch(line.trim());
    if (sectionMatch != null) {
      currentSection = _canonicalFieldKey(sectionMatch.group(1)!.trim());
      sectionLines.putIfAbsent(currentSection, () => <String>[]);
      continue;
    }
    if (currentSection != null) {
      sectionLines[currentSection]!.add(line);
      continue;
    }
    final fieldMatch = _structuredFieldLinePattern.firstMatch(line.trim());
    if (fieldMatch != null) {
      final key = _canonicalFieldKey(fieldMatch.group(1)!.trim());
      final value = fieldMatch.group(2)!.trim();
      fields[key] = value;
      continue;
    }
    summaryLines.add(line);
  }

  for (final entry in sectionLines.entries) {
    final text = entry.value.join('\n').trim();
    if (entry.key == 'summary') {
      if (text.isNotEmpty) {
        summaryLines.add(text);
      }
    } else {
      fields[entry.key] = text;
    }
  }

  return (summary: summaryLines.join('\n').trim(), fields: fields);
}

String _canonicalFieldKey(String rawLabel) {
  return switch (rawLabel) {
    '定位' || '角色' => 'role',
    '核心需求' => 'need',
    '备注' => 'note',
    '引用摘要' => 'referenceSummary',
    '分类' || '类型' => 'type',
    '地点' || '位置' => 'location',
    '详情' || '附属信息' => 'detail',
    '规则摘要' || '规则' => 'ruleSummary',
    '摘要' => 'summary',
    _ => rawLabel,
  };
}

ParsedCharacterEntry _toCharacterEntry(String name, String rawBody) {
  final parsed = _parseStructuredBlock(rawBody);
  return (
    name: name,
    summary: parsed.summary,
    role: parsed.fields['role'] ?? '',
    need: parsed.fields['need'] ?? '',
    note: parsed.fields['note'] ?? '',
    referenceSummary: parsed.fields['referenceSummary'] ?? '',
  );
}

ParsedWorldEntry _toWorldEntry(String title, String rawBody) {
  final parsed = _parseStructuredBlock(rawBody);
  return (
    title: title,
    summary: parsed.summary,
    type: parsed.fields['type'] ?? '',
    location: parsed.fields['location'] ?? '',
    detail: parsed.fields['detail'] ?? '',
    ruleSummary: parsed.fields['ruleSummary'] ?? '',
    referenceSummary: parsed.fields['referenceSummary'] ?? '',
  );
}

List<ParsedCharacterEntry> parseCharacterEntries(
  String content, {
  required String fallbackName,
}) {
  final headingPattern = RegExp(r'^#{2,3}\s+(.+)$', multiLine: true);
  final matches = headingPattern.allMatches(content).toList();
  if (matches.isEmpty) {
    return [_toCharacterEntry(fallbackName, content.trim())];
  }
  final entries = <ParsedCharacterEntry>[];
  for (var i = 0; i < matches.length; i++) {
    final name = matches[i].group(1)!.trim();
    final start = matches[i].end;
    final end = i + 1 < matches.length ? matches[i + 1].start : content.length;
    final body = content.substring(start, end).trim();
    if (name.isNotEmpty) {
      entries.add(_toCharacterEntry(name, body));
    }
  }
  return entries.isEmpty
      ? [_toCharacterEntry(fallbackName, content.trim())]
      : entries;
}

List<ParsedWorldEntry> parseWorldEntries(
  String content, {
  required String fallbackTitle,
}) {
  final headingPattern = RegExp(r'^#{2,3}\s+(.+)$', multiLine: true);
  final matches = headingPattern.allMatches(content).toList();
  if (matches.isEmpty) {
    return [_toWorldEntry(fallbackTitle, content.trim())];
  }
  final entries = <ParsedWorldEntry>[];
  for (var i = 0; i < matches.length; i++) {
    final title = matches[i].group(1)!.trim();
    final start = matches[i].end;
    final end = i + 1 < matches.length ? matches[i + 1].start : content.length;
    final body = content.substring(start, end).trim();
    if (title.isNotEmpty) {
      entries.add(_toWorldEntry(title, body));
    }
  }
  return entries.isEmpty
      ? [_toWorldEntry(fallbackTitle, content.trim())]
      : entries;
}

Future<ExternalImportResult> applyExternalImportPlan({
  required ExternalImportPlan plan,
  required AppWorkspaceStore workspaceStore,
  required AppDraftStore draftStore,
}) async {
  final outlineTexts = [
    for (final item in plan.items)
      if (item.role == ImportedDocumentRole.outline) item.content.trim(),
  ];
  final detailedOutlineTexts = [
    for (final item in plan.items)
      if (item.role == ImportedDocumentRole.detailedOutline)
        item.content.trim(),
  ];
  final projectSummary = outlineTexts.isNotEmpty
      ? outlineTexts
            .map(_outlineSynopsis)
            .where((text) => text.isNotEmpty)
            .join('\n\n')
      : detailedOutlineTexts.isNotEmpty
      ? detailedOutlineTexts.first
      : '';

  final extractedGenre = outlineTexts.isNotEmpty
      ? _outlineGenreLinePattern
            .firstMatch(outlineTexts.first)
            ?.group(1)
            ?.trim()
      : null;

  final project = workspaceStore.createProject(
    projectName: plan.bookTitle.trim().isEmpty ? '导入作品' : plan.bookTitle.trim(),
    genre: (extractedGenre != null && extractedGenre.isNotEmpty)
        ? extractedGenre
        : '长篇',
    summary: projectSummary,
  );

  final allChapters = <ParsedChapter>[];
  for (final item in plan.items) {
    if (item.role == ImportedDocumentRole.manuscript) {
      allChapters.addAll(item.chapters);
    }
  }
  final chapterSummaries = _resolveOutlineChapterSummaries(
    outlineTexts: outlineTexts,
    chapters: allChapters,
  );

  final createdScenes = <SceneRecord>[];
  for (var i = 0; i < allChapters.length; i++) {
    final chapter = allChapters[i];
    workspaceStore.createScene(
      chapter.title,
      chapterLabel: '第 ${i + 1} 章',
      summary: chapterSummaries[i],
      selectNewScene: true,
    );
    final scene = workspaceStore.currentSceneOrNull;
    if (scene != null) {
      createdScenes.add(scene);
      draftStore.updateText(chapter.body);
    }
  }

  if (createdScenes.isNotEmpty) {
    final first = createdScenes.first;
    workspaceStore.updateCurrentScene(
      sceneId: first.id,
      recentLocation: first.displayLocation,
    );
  }

  var characterCount = 0;
  for (final item in plan.items) {
    if (item.role != ImportedDocumentRole.characterSetting) continue;
    final entries = parseCharacterEntries(
      item.content,
      fallbackName: _stripExtension(item.sourceName),
    );
    for (final entry in entries.reversed) {
      workspaceStore.createCharacter(
        name: entry.name,
        role: entry.role,
        note: entry.note,
        need: entry.need,
        summary: entry.summary,
        referenceSummary: entry.referenceSummary,
      );
      characterCount++;
    }
  }

  var worldNodeCount = 0;
  for (final item in plan.items) {
    if (item.role != ImportedDocumentRole.worldSetting &&
        item.role != ImportedDocumentRole.detailedOutline) {
      continue;
    }
    final isDetailed = item.role == ImportedDocumentRole.detailedOutline;
    final entries = parseWorldEntries(
      item.content,
      fallbackTitle: _stripExtension(item.sourceName),
    );
    for (final entry in entries.reversed) {
      final created = workspaceStore.createWorldNode(
        title: entry.title,
        type: entry.type.isNotEmpty ? entry.type : (isDetailed ? '细纲' : '设定'),
        location: entry.location,
        detail: entry.detail,
        summary: entry.summary,
        ruleSummary: entry.ruleSummary,
        referenceSummary: entry.referenceSummary,
      );
      if (created != null) {
        worldNodeCount++;
      }
    }
  }

  await Future.wait([
    draftStore.flushPersistence(),
    workspaceStore.flushPersistence(),
  ]);
  return ExternalImportResult(
    project: project,
    chapterCount: createdScenes.length,
    characterCount: characterCount,
    worldNodeCount: worldNodeCount,
  );
}

List<String> _resolveOutlineChapterSummaries({
  required List<String> outlineTexts,
  required List<ParsedChapter> chapters,
}) {
  if (chapters.isEmpty) return const [];
  final catalogEntries = <String>[];
  for (final outline in outlineTexts) {
    catalogEntries.addAll(_parseOutlineCatalogEntries(outline));
  }
  if (catalogEntries.isEmpty) {
    return List<String>.filled(chapters.length, '');
  }
  final remaining = List<int>.generate(catalogEntries.length, (i) => i);
  final resolved = List<String>.filled(chapters.length, '');
  final matchedChapter = List<bool>.filled(chapters.length, false);
  for (var i = 0; i < chapters.length; i++) {
    final candidates = _outlineChapterHeadingCandidates(
      chapterNumber: i + 1,
      rawTitle: chapters[i].title,
    );
    for (var j = 0; j < remaining.length; j++) {
      final entryIndex = remaining[j];
      final parsed = _matchOutlineEntryByHeading(
        catalogEntries[entryIndex],
        candidates,
      );
      if (parsed != null) {
        resolved[i] = parsed;
        matchedChapter[i] = true;
        remaining.removeAt(j);
        break;
      }
    }
  }
  if (catalogEntries.length == chapters.length) {
    for (var i = 0; i < chapters.length; i++) {
      if (matchedChapter[i]) continue;
      final entry = catalogEntries[i];
      final sep = _firstColonIndex(entry);
      if (sep != -1) {
        resolved[i] = entry.substring(sep + 1).trim();
      }
    }
  }
  return resolved;
}

List<String> _parseOutlineCatalogEntries(String outlineText) {
  final lines = outlineText.replaceAll('\r\n', '\n').split('\n');
  final entries = <String>[];
  var inCatalog = false;
  for (final rawLine in lines) {
    final trimmed = rawLine.trim();
    if (RegExp(r'^#{1,6}\s+').hasMatch(trimmed)) {
      if (inCatalog) break;
      final heading = trimmed.replaceFirst(RegExp(r'^#{1,6}\s+'), '').trim();
      inCatalog = heading == '章节目录';
      continue;
    }
    if (!inCatalog) continue;
    final bulletMatch = RegExp(r'^[-*]\s+(.*)$').firstMatch(trimmed);
    if (bulletMatch != null) {
      entries.add(bulletMatch.group(1)!.trim());
    } else if (trimmed.isNotEmpty && entries.isNotEmpty) {
      entries[entries.length - 1] = '${entries.last}\n$trimmed';
    }
  }
  return entries;
}

List<String> _outlineChapterHeadingCandidates({
  required int chapterNumber,
  required String rawTitle,
}) {
  final trimmed = rawTitle.trim();
  final padded = chapterNumber.toString().padLeft(2, '0');
  return [trimmed, '第$padded章 $trimmed', '第$chapterNumber章 $trimmed'];
}

String? _matchOutlineEntryByHeading(String entry, List<String> candidates) {
  final trimmed = entry.trim();
  for (final candidate in candidates) {
    if (candidate.isEmpty) continue;
    if (trimmed == candidate) return '';
    for (final sep in const ['：', ':']) {
      final prefix = '$candidate$sep';
      if (trimmed.startsWith(prefix)) {
        return trimmed.substring(prefix.length).trim();
      }
    }
  }
  return null;
}

int _firstColonIndex(String text) {
  final full = text.indexOf('：');
  final half = text.indexOf(':');
  if (full == -1) return half;
  if (half == -1) return full;
  return full < half ? full : half;
}

String _stripExtension(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return name;
  return name.substring(0, dot);
}

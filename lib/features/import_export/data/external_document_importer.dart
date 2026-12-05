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
  });

  final String sourceName;
  final String content;
  final ImportedDocumentRole role;

  int get charCount => content.replaceAll(RegExp(r'\s+'), '').length;

  List<ParsedChapter> get chapters => role == ImportedDocumentRole.manuscript
      ? splitManuscriptChapters(
          content,
          fallbackTitle: _stripExtension(sourceName),
        )
      : const <ParsedChapter>[];

  ImportedDocumentItem copyWith({ImportedDocumentRole? role}) {
    return ImportedDocumentItem(
      sourceName: sourceName,
      content: content,
      role: role ?? this.role,
    );
  }
}

class ExternalImportPlan {
  const ExternalImportPlan({required this.bookTitle, required this.items});

  final String bookTitle;
  final List<ImportedDocumentItem> items;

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
final _yamlFrontmatterPattern = RegExp(r'^---\s*\n[\s\S]*?\n---\s*(?:\n|$)');
final _chapterUnderscorePattern = RegExp(
  r'^(第[一二三四五六七八九十百千万零〇0-9]+[章回节卷])[_\-]+',
);

ImportedDocumentRole inferDocumentRole(
  String fileName,
  String content, {
  String? fullPath,
}) {
  final normalizedPath = (fullPath ?? '').replaceAll('\\', '/');
  if (normalizedPath.contains('/正文/') ||
      normalizedPath.contains('/chapters/')) {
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
  r'^##\s*(大纲|细纲|角色|人物|世界观|设定资料|正文)\s*$',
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
    final body = content.substring(start, end).trim();
    if (body.isEmpty) continue;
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
        content: body,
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
}) async {
  final items = <ImportedDocumentItem>[];
  for (final file in files) {
    final rawContent = file.readAsStringSync().replaceAll('\r\n', '\n').trim();
    final content = rawContent.replaceFirst(_yamlFrontmatterPattern, '').trim();
    if (content.isEmpty) continue;
    final name = file.uri.pathSegments.isEmpty
        ? file.path
        : file.uri.pathSegments.last;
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
  return ExternalImportPlan(bookTitle: resolvedTitle, items: items);
}

final _chapterHeadingLine = RegExp(
  r'^(?:#{1,3}\s+)?(第[一二三四五六七八九十百千万零〇0-9]+[章回节卷](?:(?:\s+|[:：·—\-_]+)[^\n。！？；，]{0,36})?|Chapter\s+\d+(?:[\s:.\-]+[^\n]{0,40})?)$',
  multiLine: true,
  caseSensitive: false,
);

List<ParsedChapter> splitManuscriptChapters(
  String content, {
  required String fallbackTitle,
}) {
  final normalized = content.replaceAll('\r\n', '\n').trim();
  if (normalized.isEmpty) return const <ParsedChapter>[];
  final matches = _chapterHeadingLine.allMatches(normalized).toList();
  if (matches.isEmpty) {
    final h1Match = RegExp(
      r'^#\s+([^\n]+)\s*(?:\n([\s\S]*))?$',
    ).firstMatch(normalized);
    if (h1Match != null) {
      return [
        ParsedChapter(
          title: h1Match.group(1)!.trim(),
          body: (h1Match.group(2) ?? '').trim(),
        ),
      ];
    }
    return [
      ParsedChapter(
        title: fallbackTitle.replaceFirstMapped(
          _chapterUnderscorePattern,
          (m) => '${m.group(1)} ',
        ),
        body: normalized,
      ),
    ];
  }
  final chapters = <ParsedChapter>[];
  final prefix = normalized.substring(0, matches.first.start).trim();
  if (prefix.isNotEmpty) {
    chapters.add(ParsedChapter(title: '序言', body: prefix));
  }
  for (var i = 0; i < matches.length; i++) {
    final title = matches[i].group(1)!.trim();
    final bodyStart = matches[i].end;
    final bodyEnd = i + 1 < matches.length
        ? matches[i + 1].start
        : normalized.length;
    final body = normalized.substring(bodyStart, bodyEnd).trim();
    chapters.add(ParsedChapter(title: title, body: body));
  }
  return chapters;
}

List<({String name, String summary})> parseCharacterEntries(
  String content, {
  required String fallbackName,
}) {
  final headingPattern = RegExp(r'^#{2,3}\s+(.+)$', multiLine: true);
  final matches = headingPattern.allMatches(content).toList();
  if (matches.isEmpty) {
    return [(name: fallbackName, summary: content.trim())];
  }
  final entries = <({String name, String summary})>[];
  for (var i = 0; i < matches.length; i++) {
    final name = matches[i].group(1)!.trim();
    final start = matches[i].end;
    final end = i + 1 < matches.length ? matches[i + 1].start : content.length;
    final summary = content.substring(start, end).trim();
    if (name.isNotEmpty) {
      entries.add((name: name, summary: summary));
    }
  }
  return entries.isEmpty
      ? [(name: fallbackName, summary: content.trim())]
      : entries;
}

List<({String title, String summary})> parseWorldEntries(
  String content, {
  required String fallbackTitle,
}) {
  final headingPattern = RegExp(r'^#{2,3}\s+(.+)$', multiLine: true);
  final matches = headingPattern.allMatches(content).toList();
  if (matches.isEmpty) {
    return [(title: fallbackTitle, summary: content.trim())];
  }
  final entries = <({String title, String summary})>[];
  for (var i = 0; i < matches.length; i++) {
    final title = matches[i].group(1)!.trim();
    final start = matches[i].end;
    final end = i + 1 < matches.length ? matches[i + 1].start : content.length;
    final summary = content.substring(start, end).trim();
    if (title.isNotEmpty) {
      entries.add((title: title, summary: summary));
    }
  }
  return entries.isEmpty
      ? [(title: fallbackTitle, summary: content.trim())]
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
      ? outlineTexts.join('\n\n')
      : detailedOutlineTexts.isNotEmpty
      ? detailedOutlineTexts.first
      : '';

  final project = workspaceStore.createProject(
    projectName: plan.bookTitle.trim().isEmpty ? '导入作品' : plan.bookTitle.trim(),
    summary: projectSummary,
  );

  final allChapters = <ParsedChapter>[];
  for (final item in plan.items) {
    if (item.role == ImportedDocumentRole.manuscript) {
      allChapters.addAll(item.chapters);
    }
  }

  final createdScenes = <SceneRecord>[];
  for (var i = 0; i < allChapters.length; i++) {
    final chapter = allChapters[i];
    workspaceStore.createScene(
      chapter.title,
      chapterLabel: '第 ${i + 1} 章',
      selectNewScene: true,
    );
    final scene = workspaceStore.currentSceneOrNull;
    if (scene != null) {
      createdScenes.add(scene);
      draftStore.updateText(chapter.body);
      await draftStore.flushPersistence();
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
    for (final entry in entries) {
      final created = workspaceStore.createCharacter();
      workspaceStore.updateCharacter(
        characterId: created.id,
        name: entry.name,
        summary: entry.summary,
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
    for (final entry in entries) {
      final created = workspaceStore.createWorldNode();
      if (created != null) {
        workspaceStore.updateWorldNode(
          nodeId: created.id,
          title: entry.title,
          type: isDetailed ? '细纲' : '设定',
          summary: entry.summary,
        );
        worldNodeCount++;
      }
    }
  }

  await workspaceStore.flushPersistence();
  return ExternalImportResult(
    project: project,
    chapterCount: createdScenes.length,
    characterCount: characterCount,
    worldNodeCount: worldNodeCount,
  );
}

String _stripExtension(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return name;
  return name.substring(0, dot);
}

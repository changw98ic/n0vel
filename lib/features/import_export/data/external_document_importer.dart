import 'dart:convert';
import 'dart:io';

import '../../../app/state/app_draft_store.dart';
import '../../../app/state/app_workspace_store.dart';
import '../../workbench/data/dialogue_speaker_store.dart';
import '../../workbench/data/quick_mark_store.dart';
import '../../workbench/data/sub_scene_store.dart';
import '../../workbench/domain/chapter_sub_scene_models.dart';
import '../../workbench/domain/dialogue_parser.dart';
import '../../workbench/domain/quick_mark_models.dart';
import '../../workbench/editor/workbench_word_counter.dart';
import 'import_export_progress.dart';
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

class ImportedDocumentStructure {
  const ImportedDocumentStructure({
    required this.role,
    required this.entryLevel,
    this.chapterOrder,
  });

  final ImportedDocumentRole role;
  final int entryLevel;

  /// 导出时记录的章节顺序，仅正文文件有值。
  final int? chapterOrder;
}

class ImportedDocumentItem {
  const ImportedDocumentItem({
    required this.sourceName,
    required this.content,
    required this.role,
    ParsedChapter? exportedChapter,
    this.declaredEntryLevel,
    this.declaredChapterOrder,
    this.preferredTitle,
    this.singleEntry = false,
  }) : _exportedChapter = exportedChapter;

  final String sourceName;
  final String content;
  final ImportedDocumentRole role;
  final ParsedChapter? _exportedChapter;
  final int? declaredEntryLevel;
  final int? declaredChapterOrder;

  /// 文件前置元数据提供的显示名称（章节标题、人物名或设定名）。
  final String? preferredTitle;

  /// 文件本身就是一条人物或设定档案，而不是包含多条记录的汇总文件。
  final bool singleEntry;

  int get charCount => countEffectiveWords(content);

  String get fallbackName {
    final title = preferredTitle?.trim();
    return title == null || title.isEmpty ? _stripExtension(sourceName) : title;
  }

  List<ParsedChapter> get chapters {
    if (role != ImportedDocumentRole.manuscript) return const [];
    if (_exportedChapter case final chapter?) return [chapter];
    return splitManuscriptChapters(content, fallbackTitle: fallbackName);
  }

  ImportedDocumentItem copyWith({ImportedDocumentRole? role}) {
    return ImportedDocumentItem(
      sourceName: sourceName,
      content: content,
      role: role ?? this.role,
      exportedChapter: _exportedChapter,
      declaredEntryLevel: declaredEntryLevel,
      declaredChapterOrder: declaredChapterOrder,
      preferredTitle: preferredTitle,
      singleEntry: singleEntry,
    );
  }
}

class ImportedAnnotationRecord {
  const ImportedAnnotationRecord({
    required this.category,
    required this.note,
    required this.status,
    required this.quotedText,
    required this.startOffset,
    required this.endOffset,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  final String category;
  final String note;
  final String status;
  final String quotedText;
  final int startOffset;
  final int endOffset;
  final int createdAtMs;
  final int updatedAtMs;

  Map<String, Object?> toJson() => {
    'category': category,
    'note': note,
    'status': status,
    'quotedText': quotedText,
    'startOffset': startOffset,
    'endOffset': endOffset,
    'createdAtMs': createdAtMs,
    'updatedAtMs': updatedAtMs,
  };

  static ImportedAnnotationRecord fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('批注条目格式错误');
    final category = raw['category'];
    final note = raw['note'];
    final status = raw['status'];
    final quotedText = raw['quotedText'];
    final startOffset = raw['startOffset'];
    final endOffset = raw['endOffset'];
    final createdAtMs = raw['createdAtMs'];
    final updatedAtMs = raw['updatedAtMs'];
    if (category is! String ||
        note is! String ||
        status is! String ||
        quotedText is! String ||
        startOffset is! int ||
        endOffset is! int ||
        createdAtMs is! int ||
        updatedAtMs is! int) {
      throw const FormatException('批注条目字段缺失');
    }
    if (!QuickMarkCategory.values.any((item) => item.name == category) ||
        !QuickMarkStatus.values.any((item) => item.name == status) ||
        startOffset < 0 ||
        endOffset < startOffset) {
      throw const FormatException('批注条目取值无效');
    }
    return ImportedAnnotationRecord(
      category: category,
      note: note,
      status: status,
      quotedText: quotedText,
      startOffset: startOffset,
      endOffset: endOffset,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs,
    );
  }
}

class ImportedSceneAnnotations {
  const ImportedSceneAnnotations({
    required this.sceneTitle,
    required this.chapterLabel,
    required this.annotations,
  });

  final String sceneTitle;
  final String chapterLabel;
  final List<ImportedAnnotationRecord> annotations;

  Map<String, Object?> toJson() => {
    'sceneTitle': sceneTitle,
    'chapterLabel': chapterLabel,
    'annotations': [for (final annotation in annotations) annotation.toJson()],
  };

  static ImportedSceneAnnotations fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('场景批注格式错误');
    final sceneTitle = raw['sceneTitle'];
    final chapterLabel = raw['chapterLabel'];
    final annotations = raw['annotations'];
    if (sceneTitle is! String ||
        chapterLabel is! String ||
        annotations is! List) {
      throw const FormatException('场景批注字段缺失');
    }
    return ImportedSceneAnnotations(
      sceneTitle: sceneTitle,
      chapterLabel: chapterLabel,
      annotations: [
        for (final annotation in annotations)
          ImportedAnnotationRecord.fromJson(annotation),
      ],
    );
  }
}

class ImportedSubSceneReviewRecord {
  const ImportedSubSceneReviewRecord({
    required this.category,
    required this.reviewer,
    required this.content,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  final String category;
  final String reviewer;
  final String content;
  final int createdAtMs;
  final int updatedAtMs;

  Map<String, Object?> toJson() => {
    'category': category,
    'reviewer': reviewer,
    'content': content,
    'createdAtMs': createdAtMs,
    'updatedAtMs': updatedAtMs,
  };

  static ImportedSubSceneReviewRecord fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('分场审阅记录格式错误');
    final category = raw['category'];
    final reviewer = raw['reviewer'];
    final content = raw['content'];
    final createdAtMs = raw['createdAtMs'];
    final updatedAtMs = raw['updatedAtMs'];
    if (category is! String ||
        reviewer is! String ||
        content is! String ||
        createdAtMs is! int ||
        updatedAtMs is! int) {
      throw const FormatException('分场审阅记录字段缺失');
    }
    if (!_isSubSceneReviewCategoryWire(category) ||
        reviewer.trim().isEmpty ||
        content.trim().isEmpty) {
      throw const FormatException('分场审阅记录取值无效');
    }
    return ImportedSubSceneReviewRecord(
      category: category,
      reviewer: reviewer,
      content: content,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs,
    );
  }
}

class ImportedSubSceneRecord {
  const ImportedSubSceneRecord({
    required this.title,
    required this.quotedText,
    required this.startOffset,
    required this.endOffset,
    required this.createdAtMs,
    required this.updatedAtMs,
    required this.reviews,
  });

  final String title;
  final String quotedText;
  final int startOffset;
  final int endOffset;
  final int createdAtMs;
  final int updatedAtMs;
  final List<ImportedSubSceneReviewRecord> reviews;

  Map<String, Object?> toJson() => {
    'title': title,
    'quotedText': quotedText,
    'startOffset': startOffset,
    'endOffset': endOffset,
    'createdAtMs': createdAtMs,
    'updatedAtMs': updatedAtMs,
    'reviews': [for (final review in reviews) review.toJson()],
  };

  static ImportedSubSceneRecord fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('分场记录格式错误');
    final title = raw['title'];
    final quotedText = raw['quotedText'];
    final startOffset = raw['startOffset'];
    final endOffset = raw['endOffset'];
    final createdAtMs = raw['createdAtMs'];
    final updatedAtMs = raw['updatedAtMs'];
    final reviews = raw['reviews'];
    if (title is! String ||
        quotedText is! String ||
        startOffset is! int ||
        endOffset is! int ||
        createdAtMs is! int ||
        updatedAtMs is! int ||
        reviews is! List) {
      throw const FormatException('分场记录字段缺失');
    }
    if (title.trim().isEmpty ||
        quotedText.isEmpty ||
        startOffset < 0 ||
        endOffset <= startOffset) {
      throw const FormatException('分场记录取值无效');
    }
    return ImportedSubSceneRecord(
      title: title,
      quotedText: quotedText,
      startOffset: startOffset,
      endOffset: endOffset,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs,
      reviews: [
        for (final review in reviews)
          ImportedSubSceneReviewRecord.fromJson(review),
      ],
    );
  }
}

class ImportedDialogueOverrideRecord {
  const ImportedDialogueOverrideRecord({
    required this.classification,
    required this.speakerName,
    required this.quotedText,
    required this.startOffset,
    required this.endOffset,
    required this.updatedAtMs,
  });

  final String classification;
  final String speakerName;
  final String quotedText;
  final int startOffset;
  final int endOffset;
  final int updatedAtMs;

  Map<String, Object?> toJson() => {
    'classification': classification,
    'speakerName': speakerName,
    'quotedText': quotedText,
    'startOffset': startOffset,
    'endOffset': endOffset,
    'updatedAtMs': updatedAtMs,
  };

  static ImportedDialogueOverrideRecord fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('对白分类记录格式错误');
    final classification = raw['classification'];
    final speakerName = raw['speakerName'];
    final quotedText = raw['quotedText'];
    final startOffset = raw['startOffset'];
    final endOffset = raw['endOffset'];
    final updatedAtMs = raw['updatedAtMs'];
    if (classification is! String ||
        speakerName is! String ||
        quotedText is! String ||
        startOffset is! int ||
        endOffset is! int ||
        updatedAtMs is! int) {
      throw const FormatException('对白分类记录字段缺失');
    }
    if (!_isDialogueClassificationWire(classification) ||
        quotedText.isEmpty ||
        startOffset < 0 ||
        endOffset <= startOffset ||
        (classification == 'spoken' && speakerName.trim().isEmpty)) {
      throw const FormatException('对白分类记录取值无效');
    }
    return ImportedDialogueOverrideRecord(
      classification: classification,
      speakerName: speakerName,
      quotedText: quotedText,
      startOffset: startOffset,
      endOffset: endOffset,
      updatedAtMs: updatedAtMs,
    );
  }
}

class ImportedSceneWorkbenchData {
  const ImportedSceneWorkbenchData({
    required this.sceneTitle,
    required this.chapterLabel,
    required this.subScenes,
    required this.dialogueOverrides,
  });

  final String sceneTitle;
  final String chapterLabel;
  final List<ImportedSubSceneRecord> subScenes;
  final List<ImportedDialogueOverrideRecord> dialogueOverrides;

  Map<String, Object?> toJson() => {
    'sceneTitle': sceneTitle,
    'chapterLabel': chapterLabel,
    'subScenes': [for (final subScene in subScenes) subScene.toJson()],
    'dialogueOverrides': [
      for (final override in dialogueOverrides) override.toJson(),
    ],
  };

  static ImportedSceneWorkbenchData fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('工作台记录场景格式错误');
    final sceneTitle = raw['sceneTitle'];
    final chapterLabel = raw['chapterLabel'];
    final subScenes = raw['subScenes'];
    final dialogueOverrides = raw['dialogueOverrides'];
    if (sceneTitle is! String ||
        chapterLabel is! String ||
        subScenes is! List ||
        dialogueOverrides is! List) {
      throw const FormatException('工作台记录场景字段缺失');
    }
    return ImportedSceneWorkbenchData(
      sceneTitle: sceneTitle,
      chapterLabel: chapterLabel,
      subScenes: [
        for (final subScene in subScenes)
          ImportedSubSceneRecord.fromJson(subScene),
      ],
      dialogueOverrides: [
        for (final override in dialogueOverrides)
          ImportedDialogueOverrideRecord.fromJson(override),
      ],
    );
  }
}

class DuplicateCharacterEntry {
  const DuplicateCharacterEntry({
    required this.sourceName,
    required this.role,
    required this.summary,
    required this.need,
    required this.note,
    required this.referenceSummary,
  });

  final String sourceName;
  final String role;
  final String summary;
  final String need;
  final String note;
  final String referenceSummary;
}

class DuplicateCharacterGroup {
  const DuplicateCharacterGroup({
    required this.name,
    required this.sourceNames,
    required this.entryCount,
    this.entries = const [],
  });

  final String name;
  final List<String> sourceNames;
  final int entryCount;
  final List<DuplicateCharacterEntry> entries;
}

class ExternalImportPlan {
  const ExternalImportPlan({
    required this.bookTitle,
    required this.items,
    this.unreadableFiles = const [],
    this.annotationScenes = const [],
    this.workbenchScenes = const [],
    this.mergeDuplicateCharacters = const {},
  });

  final String bookTitle;
  final List<ImportedDocumentItem> items;
  final List<String> unreadableFiles;
  final List<ImportedSceneAnnotations> annotationScenes;
  final List<ImportedSceneWorkbenchData> workbenchScenes;
  final Set<String> mergeDuplicateCharacters;

  List<DuplicateCharacterGroup> get duplicateCharacterGroups =>
      findDuplicateCharacterGroups(items);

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
    this.annotationCount = 0,
    this.subSceneCount = 0,
    this.reviewEntryCount = 0,
    this.dialogueOverrideCount = 0,
  });

  final ProjectRecord project;
  final int chapterCount;
  final int characterCount;
  final int worldNodeCount;
  final int annotationCount;
  final int subSceneCount;
  final int reviewEntryCount;
  final int dialogueOverrideCount;
}

final _chapterFileStemPattern = RegExp(
  r'^(?:第[ \t]*[一二三四五六七八九十百千万零〇○两0-9]+[ \t]*[章回节卷]|Chapter[ \t]+(?:\d+|[IVXLCDM]+)(?=$|[ \t_.\-:\]]))',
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
  r'^(第[一二三四五六七八九十百千万零〇○0-9]+[章回节卷])[_\-]+',
);
final _numericPrefixPattern = RegExp(r'^\d+[_\-]+');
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

const _manuscriptDirectoryNames = {'正文', '章节', 'chapters', 'manuscript'};
const _characterDirectoryNames = {
  '人物',
  '角色',
  '人物设定',
  '角色设定',
  '人物卡',
  '角色卡',
  'character',
  'characters',
  'cast',
  'casts',
};
const _worldDirectoryNames = {
  '世界观',
  '设定',
  '设定资料',
  'world',
  'worldbuilding',
  'lore',
  'setting',
  'settings',
};

List<String> _pathParts(String fullPath) {
  return fullPath
      .replaceAll('\\', '/')
      .split('/')
      .where((part) => part.isNotEmpty)
      .toList();
}

List<String> _directorySegments(String fullPath) {
  final parts = _pathParts(fullPath);
  if (parts.isNotEmpty) parts.removeLast();
  return parts;
}

List<String> _commonDirectoryParts(List<File> files) {
  if (files.isEmpty) return const <String>[];
  var common = _directorySegments(files.first.absolute.path);
  for (final file in files.skip(1)) {
    final parts = _directorySegments(file.absolute.path);
    var matched = 0;
    while (matched < common.length &&
        matched < parts.length &&
        common[matched] == parts[matched]) {
      matched++;
    }
    common = common.sublist(0, matched);
    if (common.isEmpty) break;
  }
  return common;
}

String _relativeImportPath(File file, List<String> rootParts) {
  if (rootParts.isEmpty) return file.absolute.path;
  final parts = _pathParts(file.absolute.path);
  if (rootParts.length >= parts.length) return file.absolute.path;
  for (var i = 0; i < rootParts.length; i++) {
    if (parts[i] != rootParts[i]) return file.absolute.path;
  }
  return parts.sublist(rootParts.length).join('/');
}

ImportedDocumentRole? _inferRoleFromDirectory(String fullPath) {
  for (final segment in _directorySegments(fullPath).reversed) {
    final normalized = segment.toLowerCase();
    if (_manuscriptDirectoryNames.contains(normalized)) {
      return ImportedDocumentRole.manuscript;
    }
    if (_characterDirectoryNames.contains(normalized)) {
      return ImportedDocumentRole.characterSetting;
    }
    if (_worldDirectoryNames.contains(normalized)) {
      return ImportedDocumentRole.worldSetting;
    }
  }
  return null;
}

bool _isInManuscriptDirectory(String fullPath) {
  return _directorySegments(
    fullPath,
  ).any((segment) => _manuscriptDirectoryNames.contains(segment.toLowerCase()));
}

bool _isInCharacterDirectory(String fullPath) {
  return _directorySegments(
    fullPath,
  ).any((segment) => _characterDirectoryNames.contains(segment.toLowerCase()));
}

Map<String, String> _parseFrontmatterFields(String content) {
  final match = _yamlFrontmatterPattern.firstMatch(content);
  if (match == null) return const <String, String>{};
  final lines = match.group(0)!.split('\n');
  final fields = <String, String>{};
  for (var i = 1; i < lines.length - 1; i++) {
    final line = lines[i];
    if (line.isEmpty ||
        line.startsWith(' ') ||
        line.startsWith('\t') ||
        line.startsWith('#')) {
      continue;
    }
    final separator = line.indexOf(':');
    if (separator <= 0) continue;
    final key = line.substring(0, separator).trim().toLowerCase();
    final value = _unquoteYamlScalar(line.substring(separator + 1));
    if (value.isNotEmpty) fields[key] = value;
  }
  return fields;
}

String _unquoteYamlScalar(String raw) {
  var value = raw.trim();
  if (value.length >= 2) {
    final first = value[0];
    final last = value[value.length - 1];
    if (first == '"' && last == '"') {
      return value.substring(1, value.length - 1).replaceAll(r'\"', '"').trim();
    }
    if (first == "'" && last == "'") {
      return value.substring(1, value.length - 1).replaceAll("''", "'").trim();
    }
  }
  final comment = value.indexOf(' #');
  if (comment >= 0) value = value.substring(0, comment).trim();
  return value;
}

String? _frontmatterPreferredTitle(
  Map<String, String> fields,
  ImportedDocumentRole role,
) {
  final title = fields['title']?.trim();
  final name = fields['name']?.trim();
  final preferred = role == ImportedDocumentRole.manuscript
      ? (title ?? name)
      : (name ?? title);
  return preferred == null || preferred.isEmpty ? null : preferred;
}

bool _isSingleEntryDocument({
  required ImportedDocumentRole role,
  required Map<String, String> frontmatter,
  required String fullPath,
}) {
  final hasName = (frontmatter['name']?.trim().isNotEmpty ?? false);
  return switch (role) {
    ImportedDocumentRole.characterSetting =>
      hasName || _isInCharacterDirectory(fullPath),
    ImportedDocumentRole.worldSetting => hasName,
    _ => false,
  };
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

final _outlineContentHint = RegExp(r'(全书总纲|故事总纲|作品总纲|总纲|分卷大纲|作品大纲|全书大纲|故事大纲)');
final _detailedOutlineContentHint = RegExp(r'(分场细纲|章节细纲|细纲)');
final _characterContentHint = RegExp(r'(人物志|人物档案|人物设定|角色设定|人物表)');

ImportedDocumentRole? _inferRoleFromContentHeaders(String content) {
  final lines = content.replaceAll('\r\n', '\n').split('\n');
  var checked = 0;
  for (final rawLine in lines) {
    final trimmed = rawLine.trim();
    if (trimmed.isEmpty || trimmed == '---') continue;
    checked++;
    if (checked > 4) break;
    final normalized = trimmed
        .replaceFirst(RegExp(r'^#{1,6}[ \t]*'), '')
        .replaceAll(RegExp(r'[《》【】\[\]]'), '')
        .trim();
    if (_detailedOutlineContentHint.hasMatch(normalized)) {
      return ImportedDocumentRole.detailedOutline;
    }
    if (_outlineContentHint.hasMatch(normalized)) {
      return ImportedDocumentRole.outline;
    }
    if (_characterContentHint.hasMatch(normalized)) {
      return ImportedDocumentRole.characterSetting;
    }
  }
  return null;
}

ImportedDocumentRole inferDocumentRole(
  String fileName,
  String content, {
  String? fullPath,
}) {
  if (fullPath != null) {
    if (_isInManuscriptDirectory(fullPath)) {
      return ImportedDocumentRole.manuscript;
    }
    final directoryRole = _inferRoleFromDirectory(fullPath);
    if (directoryRole != null) return directoryRole;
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
  final contentRole = _inferRoleFromContentHeaders(content);
  if (contentRole != null) {
    return contentRole;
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
  ImportExportProgressCallback? onProgress,
}) async {
  await reportImportExportProgress(onProgress, '正在读取文件或解压压缩包…');
  final collected = collectImportFilesSync(rawPaths);
  try {
    final resolvedSuggested =
        suggestedTitle ??
        _inferSuggestedTitleFromExtracted(collected) ??
        _inferSuggestedTitle(rawPaths);
    await reportImportExportProgress(onProgress, '正在读取批注与工作台记录…');
    final payload = _loadImportedPayload(
      collected: collected,
      rawPaths: rawPaths,
    );
    return await prepareExternalImportFromFiles(
      collected.files,
      suggestedTitle: resolvedSuggested,
      unreadableFiles: [...collected.unreadableFiles, ...payload.errors],
      annotationScenes: payload.annotationScenes,
      workbenchScenes: payload.workbenchScenes,
      fileStructures: payload.fileStructures,
      onProgress: onProgress,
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

typedef _ImportPayload = ({
  List<ImportedSceneAnnotations> annotationScenes,
  List<ImportedSceneWorkbenchData> workbenchScenes,
  Map<String, ImportedDocumentStructure> fileStructures,
  List<String> errors,
});

_ImportPayload _loadImportedPayload({
  required CollectedImportFiles collected,
  required List<String> rawPaths,
}) {
  final roots = <Directory>[...collected.tempDirectories];
  for (final raw in rawPaths) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    final type = FileSystemEntity.typeSync(trimmed);
    if (type == FileSystemEntityType.directory) {
      roots.add(Directory(trimmed));
    }
  }
  final payloadFiles = <({File file, bool isWorkbench})>[];
  final structureFiles = <File>[];
  for (final root in roots) {
    if (!root.existsSync()) continue;
    for (final entity in root.listSync(recursive: true, followLinks: false)) {
      if (entity is! File || entity.uri.pathSegments.isEmpty) continue;
      final name = entity.uri.pathSegments.last;
      if (name == '批注.json') {
        payloadFiles.add((file: entity, isWorkbench: false));
      } else if (name == '工作台记录.json') {
        payloadFiles.add((file: entity, isWorkbench: true));
      } else if (name == '作品结构.json') {
        structureFiles.add(entity);
      }
    }
  }
  final annotationScenes = <ImportedSceneAnnotations>[];
  final workbenchScenes = <ImportedSceneWorkbenchData>[];
  final fileStructures = <String, ImportedDocumentStructure>{};
  final errors = <String>[];
  for (final payload in payloadFiles) {
    final file = payload.file;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map || decoded['schemaVersion'] != 1) {
        throw const FormatException('导入记录版本不支持');
      }
      final rawScenes = decoded['scenes'];
      if (rawScenes is! List) {
        throw const FormatException('导入记录缺少场景列表');
      }
      if (payload.isWorkbench) {
        for (final rawScene in rawScenes) {
          workbenchScenes.add(ImportedSceneWorkbenchData.fromJson(rawScene));
        }
      } else {
        for (final rawScene in rawScenes) {
          annotationScenes.add(ImportedSceneAnnotations.fromJson(rawScene));
        }
      }
    } on FormatException {
      errors.add(file.path);
    } on FileSystemException {
      errors.add(file.path);
    }
  }
  for (final file in structureFiles) {
    try {
      _readImportedFileStructures(file, fileStructures);
    } on FormatException {
      errors.add(file.path);
    } on FileSystemException {
      errors.add(file.path);
    }
  }
  return (
    annotationScenes: annotationScenes,
    workbenchScenes: workbenchScenes,
    fileStructures: fileStructures,
    errors: errors,
  );
}

void _readImportedFileStructures(
  File manifestFile,
  Map<String, ImportedDocumentStructure> target,
) {
  final decoded = jsonDecode(manifestFile.readAsStringSync());
  if (decoded is! Map || decoded['schemaVersion'] != 1) {
    throw const FormatException('作品结构文件版本不支持');
  }
  final rawFiles = decoded['files'];
  if (rawFiles is! List) {
    throw const FormatException('作品结构文件缺少文件列表');
  }
  final manifestDirectory = manifestFile.parent.absolute;
  final directoryPrefix =
      manifestDirectory.path.endsWith(Platform.pathSeparator)
      ? manifestDirectory.path
      : '${manifestDirectory.path}${Platform.pathSeparator}';
  final parsedEntries = <String, ImportedDocumentStructure>{};
  for (final rawFile in rawFiles) {
    if (rawFile is! Map) {
      throw const FormatException('作品结构文件条目格式错误');
    }
    final path = rawFile['path'];
    final roleName = rawFile['role'];
    final entryLevel = rawFile['entryLevel'];
    final rawOrder = rawFile['order'];
    if (path is! String ||
        path.trim().isEmpty ||
        roleName is! String ||
        entryLevel is! int ||
        entryLevel < 1 ||
        entryLevel > 6) {
      throw const FormatException('作品结构文件条目字段缺失');
    }
    final role = switch (roleName) {
      'manuscript' => ImportedDocumentRole.manuscript,
      'characterSetting' => ImportedDocumentRole.characterSetting,
      'worldSetting' => ImportedDocumentRole.worldSetting,
      'detailedOutline' => ImportedDocumentRole.detailedOutline,
      _ => throw const FormatException('作品结构文件条目用途无效'),
    };
    if (rawOrder != null && (rawOrder is! int || rawOrder < 1)) {
      throw const FormatException('作品结构文件条目顺序无效');
    }
    final chapterOrder = rawOrder as int?;
    if (role == ImportedDocumentRole.manuscript && chapterOrder == null) {
      throw const FormatException('作品结构文件条目缺少章节顺序');
    }
    final resolved = File.fromUri(manifestDirectory.uri.resolve(path)).absolute;
    if (!resolved.path.startsWith(directoryPrefix)) {
      throw const FormatException('作品结构文件条目路径无效');
    }
    parsedEntries[resolved.path] = ImportedDocumentStructure(
      role: role,
      entryLevel: entryLevel,
      chapterOrder: chapterOrder,
    );
  }
  target.addAll(parsedEntries);
}

Future<ExternalImportPlan> prepareExternalImportFromFiles(
  List<File> files, {
  String? suggestedTitle,
  List<String> unreadableFiles = const [],
  List<ImportedSceneAnnotations> annotationScenes = const [],
  List<ImportedSceneWorkbenchData> workbenchScenes = const [],
  Map<String, ImportedDocumentStructure> fileStructures = const {},
  ImportExportProgressCallback? onProgress,
}) async {
  final items = <ImportedDocumentItem>[];
  await reportImportExportProgress(
    onProgress,
    files.isEmpty ? '正在整理导入预览…' : '正在识别导入文件（共 ${files.length} 个）…',
    fraction: files.isEmpty ? null : 0,
  );
  final reportEvery = files.length <= 50 ? 1 : (files.length / 50).ceil();
  final importRootParts = files.length > 1
      ? _commonDirectoryParts(files)
      : const <String>[];
  for (var i = 0; i < files.length; i++) {
    final file = files[i];
    final relativePath = _relativeImportPath(file, importRootParts);
    final rawContent = file.readAsStringSync();
    final name = file.uri.pathSegments.isEmpty
        ? file.path
        : file.uri.pathSegments.last;
    final declaredStructure = fileStructures[file.absolute.path];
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
          declaredChapterOrder: declaredStructure?.chapterOrder,
        ),
      );
    } else {
      final normalizedRaw = rawContent.replaceAll('\r\n', '\n');
      final frontmatter = _parseFrontmatterFields(normalizedRaw);
      final content = normalizedRaw
          .replaceAll(_blankBoundaryLines, '')
          .replaceFirst(_yamlFrontmatterPattern, '');
      if (content.trim().isNotEmpty) {
        if (declaredStructure != null) {
          final role = declaredStructure.role;
          items.add(
            ImportedDocumentItem(
              sourceName: name,
              content: content,
              role: role,
              declaredEntryLevel: declaredStructure.entryLevel,
              preferredTitle: _frontmatterPreferredTitle(frontmatter, role),
              singleEntry: _isSingleEntryDocument(
                role: role,
                frontmatter: frontmatter,
                fullPath: relativePath,
              ),
            ),
          );
        } else {
          final split = _trySplitStandardSections(name, content);
          if (split != null) {
            items.addAll(split);
          } else {
            final role = inferDocumentRole(
              name,
              content,
              fullPath: relativePath,
            );
            items.add(
              ImportedDocumentItem(
                sourceName: name,
                content: content,
                role: role,
                preferredTitle: _frontmatterPreferredTitle(frontmatter, role),
                singleEntry: _isSingleEntryDocument(
                  role: role,
                  frontmatter: frontmatter,
                  fullPath: relativePath,
                ),
              ),
            );
          }
        }
      }
    }
    final processedFiles = i + 1;
    if (processedFiles % reportEvery == 0 || processedFiles == files.length) {
      await reportImportExportProgress(
        onProgress,
        '正在识别导入文件（$processedFiles/${files.length} 个）…',
        fraction: processedFiles / files.length,
      );
    }
  }
  final orderedChapterItems =
      [
        for (final item in items)
          if (item.role == ImportedDocumentRole.manuscript &&
              item.declaredChapterOrder != null)
            item,
      ]..sort(
        (left, right) =>
            left.declaredChapterOrder!.compareTo(right.declaredChapterOrder!),
      );
  if (orderedChapterItems.isNotEmpty) {
    var nextOrderedIndex = 0;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.role == ImportedDocumentRole.manuscript &&
          item.declaredChapterOrder != null) {
        items[i] = orderedChapterItems[nextOrderedIndex++];
      }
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
    annotationScenes: annotationScenes,
    workbenchScenes: workbenchScenes,
  );
}

final _chapterHeadingLine = RegExp(
  r'^[ \t\u3000]*(?:#{1,3}[ \t]+)?(第[ \t\u3000]*[一二三四五六七八九十百千万零〇○两0-9]+[ \t\u3000]*[章回节卷](?:(?:[ \t\u3000]+|[:：·—\-_]+)[^\n。]{0,80})?|Chapter[ \t]+(?:\d+|[IVXLCDM]+)(?=[ \t:.\-\]]|$)(?:[ \t:.\-]+[^\n]{0,80})?)[ \t\u3000]*$',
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

class ParsedCharacterSupplement {
  const ParsedCharacterSupplement({required this.title, required this.summary});

  final String title;
  final String summary;
}

class ParsedCharacterDocument {
  const ParsedCharacterDocument({
    required this.entries,
    required this.supplements,
  });

  final List<ParsedCharacterEntry> entries;
  final List<ParsedCharacterSupplement> supplements;
}

typedef ParsedWorldEntry = ({
  String title,
  String summary,
  String type,
  String location,
  String detail,
  String ruleSummary,
  String referenceSummary,
});

class _MarkdownTable {
  const _MarkdownTable({
    required this.header,
    required this.rows,
    required this.startLine,
    required this.endLine,
    required this.sectionHeading,
  });

  final List<String> header;
  final List<List<String>> rows;
  final int startLine;
  final int endLine;
  final String? sectionHeading;
}

class _HeadingLine {
  const _HeadingLine({
    required this.level,
    required this.title,
    required this.lineIndex,
  });

  final int level;
  final String title;
  final int lineIndex;
}

final _anyMarkdownHeading = RegExp(r'^(#{1,6})[ \t]+(.+?)[ \t]*$');
final _tableSeparatorCell = RegExp(r'^:?-{2,}:?$');
final _tablePlaceholderValue = RegExp(r'^[-—–·\s/]+$');
final _genericDocumentHeading = RegExp(
  r'^(世界观|设定|设定资料|细纲|大纲|人物|角色|人物志|人物设定|角色设定|人物档案|全书总纲|总纲)$',
);
final _nameSectionKeywords = RegExp(
  r'(师徒|父女|父子|母女|母子|关系|人物|角色|身份|档案|资料|设定|阵营|势力|其他|其它|主要|次要|核心|群像|配角|主角|名录|总览|一览|概览|说明|备注|习惯|性格|背景|经历|结局|伏笔|戏份|线索|线索表|档案表|人物表)',
);

String _cleanInlineMarkdown(String raw) {
  return raw
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (match) => match.group(1)!)
      .replaceAllMapped(RegExp(r'__(.+?)__'), (match) => match.group(1)!)
      .replaceAll('`', '')
      .trim();
}

List<String> _splitMarkdownTableRow(String line) {
  var trimmed = line.trim();
  if (trimmed.startsWith('|')) trimmed = trimmed.substring(1);
  if (trimmed.endsWith('|')) trimmed = trimmed.substring(0, trimmed.length - 1);
  return [
    for (final cell in trimmed.split(RegExp(r'(?<!\\)\|')))
      _cleanInlineMarkdown(cell.replaceAll(r'\|', '|').trim()),
  ];
}

bool _isTableSeparatorLine(String line) {
  if (!line.contains('|') && !line.contains('-')) return false;
  final cells = _splitMarkdownTableRow(line);
  return cells.isNotEmpty && cells.every(_tableSeparatorCell.hasMatch);
}

List<_MarkdownTable> _extractMarkdownTables(List<String> lines) {
  final tables = <_MarkdownTable>[];
  String? lastHeading;
  var i = 0;
  while (i < lines.length) {
    final heading = _anyMarkdownHeading.firstMatch(lines[i].trim());
    if (heading != null) {
      final level = heading.group(1)!.length;
      if (level >= 2) {
        lastHeading = _cleanInlineMarkdown(heading.group(2)!.trim());
      }
      i++;
      continue;
    }
    if (i + 1 < lines.length &&
        lines[i].contains('|') &&
        _isTableSeparatorLine(lines[i + 1])) {
      final header = _splitMarkdownTableRow(lines[i]);
      final rows = <List<String>>[];
      var j = i + 2;
      while (j < lines.length &&
          lines[j].trim().isNotEmpty &&
          lines[j].contains('|') &&
          !_anyMarkdownHeading.hasMatch(lines[j].trim())) {
        if (!_isTableSeparatorLine(lines[j])) {
          rows.add(_splitMarkdownTableRow(lines[j]));
        }
        j++;
      }
      if (header.isNotEmpty) {
        tables.add(
          _MarkdownTable(
            header: header,
            rows: rows,
            startLine: i,
            endLine: j,
            sectionHeading: lastHeading,
          ),
        );
      }
      i = j;
      continue;
    }
    i++;
  }
  return tables;
}

int _findTableColumn(
  List<String> header,
  List<String> exactAliases,
  List<String> containsAliases,
) {
  final normalized = [
    for (final cell in header)
      cell.replaceAll(RegExp(r'[\s*`：:]'), '').toLowerCase(),
  ];
  for (var i = 0; i < normalized.length; i++) {
    if (exactAliases.contains(normalized[i])) return i;
  }
  for (var i = 0; i < normalized.length; i++) {
    if (containsAliases.any((alias) => normalized[i].contains(alias))) {
      return i;
    }
  }
  return -1;
}

String _cellAt(List<String> row, int index) {
  if (index < 0 || index >= row.length) return '';
  return row[index].replaceAll('\n', ' ').trim();
}

bool _looksLikeCharacterName(String raw) {
  final name = _cleanInlineMarkdown(raw).trim();
  if (name.isEmpty) return false;
  if (_nameSectionKeywords.hasMatch(name)) return false;
  if (_looksLikeWorldFieldHeading(name)) return false;
  if (RegExp(r'^第\s*[0-9一二三四五六七八九十百千万零〇两]+\s*[章节回卷部篇册集]').hasMatch(name)) {
    return false;
  }
  if (RegExp(r'[，,。！？!?；;]').hasMatch(name)) return false;
  if (RegExp(r'^[A-Za-z0-9]').hasMatch(name)) {
    return RegExp(r"^[A-Za-z0-9][A-Za-z0-9 .'’()（）\-]*$").hasMatch(name);
  }
  return true;
}

bool _looksLikeWorldFieldHeading(String rawTitle) {
  final title = rawTitle.trim();
  if (title.isEmpty) return false;
  final key = _canonicalFieldKey(title);
  if (const {
    'role',
    'need',
    'note',
    'referenceSummary',
    'type',
    'location',
    'detail',
    'ruleSummary',
    'summary',
  }.contains(key)) {
    return true;
  }
  return RegExp(
    r'^(禁忌|规则|历史|特点|说明|能力|限制|弱点|目标|关系|外貌|性格|背景|等级|体系|代价|来源)$',
  ).hasMatch(title);
}

bool _isGenericCharacterSectionHeading(String heading) {
  final normalized = heading.replaceAll(RegExp(r'[\s：:·\-—()（）]'), '');
  return RegExp(
    r'^(人物|角色|人物表|人物档案|人物志|人物设定|角色设定|人物介绍|人物关系|人物关系表|主要人物|重要人物|人物一览|角色一览|人物列表|人物清单|cast|characters?)$',
    caseSensitive: false,
  ).hasMatch(normalized);
}

String _stripTableRangesFromLines(
  List<String> lines,
  List<_MarkdownTable> tables,
  int startLine,
  int endLine,
) {
  final tableLines = <int>{};
  for (final table in tables) {
    if (table.endLine <= startLine || table.startLine >= endLine) continue;
    final from = table.startLine < startLine ? startLine : table.startLine;
    final to = table.endLine > endLine ? endLine : table.endLine;
    for (var line = from; line < to; line++) {
      tableLines.add(line);
    }
  }
  return [
    for (var i = startLine; i < endLine; i++)
      if (!tableLines.contains(i)) lines[i],
  ].join('\n').trim();
}

({String summary, Map<String, String> fields}) _parseStructuredBlock(
  String rawBody, {
  required int entryLevel,
  required Set<String> structuredFieldKeys,
}) {
  final normalized = rawBody.replaceAll('\r\n', '\n');
  final lines = normalized.split('\n');
  final fields = <String, String>{};
  final sectionLines = <String, List<String>>{};
  final summaryLines = <String>[];
  String? currentFieldKey;
  int? currentFieldLevel;
  int? rawSectionLevel;
  int? rawSectionExportLevel;

  void putField(String key, String value) {
    final trimmedValue = value.trim();
    if (trimmedValue.isEmpty) return;
    final existing = fields[key];
    if (existing == null || existing.isEmpty) {
      fields[key] = trimmedValue;
    } else if (existing != trimmedValue) {
      fields[key] = '$existing\n$trimmedValue';
    }
  }

  String nestedHeadingLine(String rawTitle, int exportedLevel) {
    final level = exportedLevel.clamp(1, 6);
    return '${'#' * level} ${rawTitle.trim()}';
  }

  for (final line in lines) {
    final trimmed = line.trim();
    final heading = _anyMarkdownHeading.firstMatch(trimmed);
    if (heading != null) {
      final level = heading.group(1)!.length;
      final rawTitle = heading.group(2)!.trim();
      final label = _cleanInlineMarkdown(rawTitle);
      final key = _canonicalFieldKey(label);
      final isFieldHeading =
          level > entryLevel && structuredFieldKeys.contains(key);

      if (rawSectionLevel != null) {
        if (level > rawSectionLevel) {
          final parentExportedLevel = rawSectionExportLevel ?? 4;
          summaryLines.add(
            nestedHeadingLine(
              rawTitle,
              parentExportedLevel + (level - rawSectionLevel),
            ),
          );
          continue;
        }
        rawSectionLevel = null;
        rawSectionExportLevel = null;
      }

      if (currentFieldKey != null) {
        if (currentFieldLevel != null && level > currentFieldLevel) {
          sectionLines[currentFieldKey]!.add(
            nestedHeadingLine(rawTitle, 4 + (level - currentFieldLevel)),
          );
          continue;
        }
        currentFieldKey = null;
        currentFieldLevel = null;
      }

      if (isFieldHeading) {
        currentFieldKey = key;
        currentFieldLevel = level;
        sectionLines.putIfAbsent(key, () => <String>[]);
      } else {
        rawSectionLevel = level;
        final exportedLevel = level > entryLevel ? 3 + (level - entryLevel) : 4;
        rawSectionExportLevel = exportedLevel.clamp(4, 6);
        summaryLines.add(nestedHeadingLine(rawTitle, exportedLevel));
      }
      continue;
    }

    if (rawSectionLevel != null) {
      summaryLines.add(line.trimRight());
      continue;
    }
    if (currentFieldKey != null) {
      sectionLines[currentFieldKey]!.add(line.trimRight());
      continue;
    }
    final fieldMatch = _structuredFieldLinePattern.firstMatch(trimmed);
    if (fieldMatch != null) {
      final label = fieldMatch.group(1)!.trim();
      final key = _canonicalFieldKey(label);
      if (structuredFieldKeys.contains(key)) {
        putField(key, fieldMatch.group(2)!);
      } else {
        summaryLines.add(line.trimRight());
      }
      continue;
    }
    summaryLines.add(line.trimRight());
  }

  for (final entry in sectionLines.entries) {
    putField(entry.key, entry.value.join('\n'));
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

const _characterStructuredFieldKeys = {
  'role',
  'need',
  'note',
  'referenceSummary',
};
const _worldStructuredFieldKeys = {
  'type',
  'location',
  'detail',
  'ruleSummary',
  'referenceSummary',
};

ParsedCharacterEntry _toCharacterEntry(
  String name,
  String rawBody, {
  required int entryLevel,
}) {
  final parsed = _parseStructuredBlock(
    rawBody,
    entryLevel: entryLevel,
    structuredFieldKeys: _characterStructuredFieldKeys,
  );
  return (
    name: _cleanInlineMarkdown(name),
    summary: parsed.summary,
    role: parsed.fields['role'] ?? '',
    need: parsed.fields['need'] ?? '',
    note: parsed.fields['note'] ?? '',
    referenceSummary: parsed.fields['referenceSummary'] ?? '',
  );
}

ParsedWorldEntry _toWorldEntry(
  String title,
  String rawBody, {
  required int entryLevel,
}) {
  final parsed = _parseStructuredBlock(
    rawBody,
    entryLevel: entryLevel,
    structuredFieldKeys: _worldStructuredFieldKeys,
  );
  return (
    title: _cleanInlineMarkdown(title),
    summary: parsed.summary,
    type: parsed.fields['type'] ?? '',
    location: parsed.fields['location'] ?? '',
    detail: parsed.fields['detail'] ?? '',
    ruleSummary: parsed.fields['ruleSummary'] ?? '',
    referenceSummary: parsed.fields['referenceSummary'] ?? '',
  );
}

ParsedCharacterEntry? _parseCharacterTableRow({
  required List<String> header,
  required List<String> row,
  required int nameColumn,
  required String? sectionHeading,
}) {
  final rawName = _cellAt(row, nameColumn);
  if (rawName.isEmpty || _tablePlaceholderValue.hasMatch(rawName)) return null;
  final name = _cleanInlineMarkdown(rawName);
  if (name.isEmpty) return null;
  final summaryParts = <String>[];
  final extraLines = <String>[];
  var role = '';
  var need = '';
  var note = '';
  var referenceSummary = '';

  void appendValue(String key, String value) {
    if (value.isEmpty) return;
    switch (key) {
      case 'role':
        role = role.isEmpty ? value : '$role\n$value';
      case 'need':
        need = need.isEmpty ? value : '$need\n$value';
      case 'note':
        note = note.isEmpty ? value : '$note\n$value';
      case 'reference':
        referenceSummary = referenceSummary.isEmpty
            ? value
            : '$referenceSummary\n$value';
      case 'summary':
        summaryParts.add(value);
    }
  }

  for (var i = 0; i < header.length; i++) {
    if (i == nameColumn) continue;
    final label = header[i].trim();
    if (label.isEmpty) continue;
    final value = _cellAt(row, i);
    if (value.isEmpty || _tablePlaceholderValue.hasMatch(value)) continue;
    final normalized = label.replaceAll(RegExp(r'[\s*`：:]'), '').toLowerCase();
    if (RegExp(r'(身份|定位|职位|头衔|阵营|职业|role)').hasMatch(normalized)) {
      appendValue('role', value);
    } else if (RegExp(
      r'(核心需求|需求|目标|动机|欲望|目的|need|goal)',
    ).hasMatch(normalized)) {
      appendValue('need', value);
    } else if (RegExp(r'(备注|注释|note)').hasMatch(normalized)) {
      appendValue('note', value);
    } else if (RegExp(r'(引用摘要|参考摘要|reference)').hasMatch(normalized)) {
      appendValue('reference', value);
    } else if (RegExp(
      r'(简介|概述|概要|描述|性格|外貌|形象|设定|小传|summary|description)',
    ).hasMatch(normalized)) {
      appendValue('summary', value);
    } else {
      extraLines.add('- $label：$value');
    }
  }
  if (sectionHeading != null &&
      sectionHeading.trim().isNotEmpty &&
      !_isGenericCharacterSectionHeading(sectionHeading)) {
    extraLines.insert(0, '- 分组：${sectionHeading.trim()}');
  }
  if (extraLines.isNotEmpty) summaryParts.add(extraLines.join('\n'));
  return (
    name: name,
    summary: summaryParts.join('\n\n').trim(),
    role: role,
    need: need,
    note: note,
    referenceSummary: referenceSummary,
  );
}

String _flattenMarkdownHeadingLines(String text) {
  return text
      .split('\n')
      .map((line) {
        final match = _anyMarkdownHeading.firstMatch(line.trim());
        if (match == null) return line;
        return _cleanInlineMarkdown(match.group(2)!);
      })
      .join('\n')
      .trim();
}

ParsedCharacterDocument parseCharacterDocument(
  String content, {
  required String fallbackName,
  int? declaredEntryLevel,
  String? singleEntryName,
}) {
  if (singleEntryName != null && singleEntryName.trim().isNotEmpty) {
    final trimmed = content.trim();
    if (trimmed.isEmpty) {
      return const ParsedCharacterDocument(entries: [], supplements: []);
    }
    return ParsedCharacterDocument(
      entries: [
        _toCharacterEntry(singleEntryName.trim(), trimmed, entryLevel: 2),
      ],
      supplements: const [],
    );
  }
  final lines = content.replaceAll('\r\n', '\n').split('\n');
  final tables = _extractMarkdownTables(lines);
  final headings = <_HeadingLine>[
    for (var i = 0; i < lines.length; i++)
      if (_anyMarkdownHeading.firstMatch(lines[i].trim()) case final match?)
        _HeadingLine(
          level: match.group(1)!.length,
          title: _cleanInlineMarkdown(match.group(2)!),
          lineIndex: i,
        ),
  ];
  final entries = <({int lineIndex, int order, ParsedCharacterEntry entry})>[];
  var order = 0;

  final characterTables = <_MarkdownTable>[];
  for (final table in tables) {
    final nameColumn = _findTableColumn(
      table.header,
      const [
        '姓名',
        '名字',
        '人名',
        '名称',
        '人物',
        '角色',
        '人物名',
        '角色名',
        '人物名称',
        '角色名称',
        'name',
        'character',
      ],
      const ['姓名', '名字', '角色名', '人物名'],
    );
    if (nameColumn < 0) continue;
    var converted = false;
    for (final row in table.rows) {
      final parsed = _parseCharacterTableRow(
        header: table.header,
        row: row,
        nameColumn: nameColumn,
        sectionHeading: table.sectionHeading,
      );
      if (parsed == null) continue;
      converted = true;
      entries.add((lineIndex: table.startLine, order: order++, entry: parsed));
    }
    if (converted) characterTables.add(table);
  }

  final h2 = headings
      .where(
        (heading) =>
            heading.level == 2 &&
            !_genericDocumentHeading.hasMatch(heading.title.trim()),
      )
      .toList();
  final h3 = headings.where((heading) => heading.level == 3).toList();
  int? entryLevel = declaredEntryLevel;
  if (entryLevel == null) {
    if (h3.isNotEmpty &&
        (h2.isEmpty ||
            (h3.any((heading) => _looksLikeCharacterName(heading.title)) &&
                !h2.any(
                  (heading) => _looksLikeCharacterName(heading.title),
                )))) {
      entryLevel = 3;
    } else if (h2.isNotEmpty) {
      entryLevel = 2;
    } else if (h3.isNotEmpty) {
      entryLevel = 3;
    }
  }

  final coveredLines = List<bool>.filled(lines.length, false);
  if (entryLevel != null) {
    final entryHeadings = <({int headingIndex, _HeadingLine heading})>[
      for (var i = 0; i < headings.length; i++)
        if (headings[i].level == entryLevel)
          (headingIndex: i, heading: headings[i]),
    ];
    for (final entryHeading in entryHeadings) {
      final heading = entryHeading.heading;
      var endLine = lines.length;
      for (
        var next = entryHeading.headingIndex + 1;
        next < headings.length;
        next++
      ) {
        if (headings[next].level <= entryLevel) {
          endLine = headings[next].lineIndex;
          break;
        }
      }
      final contentStart = heading.lineIndex + 1;
      if (declaredEntryLevel == null) {
        if (!_looksLikeCharacterName(heading.title)) continue;
        final hasCharacterTable = characterTables.any(
          (table) =>
              table.startLine >= contentStart && table.startLine < endLine,
        );
        if (hasCharacterTable) continue;
      }
      for (var line = heading.lineIndex; line < endLine; line++) {
        coveredLines[line] = true;
      }
      final rawBody = contentStart < endLine
          ? _stripTableRangesFromLines(
              lines,
              characterTables,
              contentStart,
              endLine,
            )
          : '';
      entries.add((
        lineIndex: heading.lineIndex,
        order: order++,
        entry: _toCharacterEntry(
          heading.title,
          rawBody,
          entryLevel: entryLevel,
        ),
      ));
    }
  }

  final tableLines = <int>{};
  for (final table in characterTables) {
    for (var line = table.startLine; line < table.endLine; line++) {
      tableLines.add(line);
    }
  }

  final orphanSections = <String>[];
  var parentTitle = '';
  final bodyLines = <String>[];

  void flushOuterSection() {
    final body = bodyLines.join('\n').trim();
    bodyLines.clear();
    final title = parentTitle;
    parentTitle = '';
    if (body.isEmpty) return;
    orphanSections.add(title.isEmpty ? body : '$title\n$body');
  }

  for (var i = 0; i < lines.length; i++) {
    if (coveredLines[i]) {
      flushOuterSection();
      continue;
    }
    if (tableLines.contains(i)) continue;
    final rawLine = lines[i];
    final trimmed = rawLine.trim();
    if (trimmed.isEmpty) {
      if (bodyLines.isNotEmpty) bodyLines.add('');
      continue;
    }
    final headingMatch = _anyMarkdownHeading.firstMatch(trimmed);
    if (headingMatch != null) {
      flushOuterSection();
      final level = headingMatch.group(1)!.length;
      final title = _cleanInlineMarkdown(headingMatch.group(2)!);
      parentTitle =
          level >= 2 && !_genericDocumentHeading.hasMatch(title.trim())
          ? title
          : '';
      continue;
    }
    bodyLines.add(rawLine.trimRight());
  }
  flushOuterSection();

  final supplements = <ParsedCharacterSupplement>[];
  if (orphanSections.isNotEmpty) {
    final summary = _flattenMarkdownHeadingLines(orphanSections.join('\n\n'));
    if (summary.isNotEmpty) {
      supplements.add(
        ParsedCharacterSupplement(
          title: fallbackName.trim().isEmpty ? '人物资料' : fallbackName.trim(),
          summary: summary,
        ),
      );
    }
  }

  entries.sort((a, b) {
    final line = a.lineIndex.compareTo(b.lineIndex);
    return line != 0 ? line : a.order.compareTo(b.order);
  });
  return ParsedCharacterDocument(
    entries: [for (final item in entries) item.entry],
    supplements: supplements,
  );
}

List<DuplicateCharacterGroup> findDuplicateCharacterGroups(
  List<ImportedDocumentItem> items,
) {
  final sourceNamesByName = <String, List<String>>{};
  final entriesByName = <String, List<DuplicateCharacterEntry>>{};
  final entryCountByName = <String, int>{};
  final order = <String>[];
  for (final item in items) {
    if (item.role != ImportedDocumentRole.characterSetting) continue;
    final parsed = parseCharacterDocument(
      item.content,
      fallbackName: item.fallbackName,
      declaredEntryLevel: item.declaredEntryLevel,
      singleEntryName: item.singleEntry ? item.fallbackName : null,
    );
    for (final entry in parsed.entries) {
      final name = entry.name.trim();
      if (name.isEmpty) continue;
      final sources = sourceNamesByName.putIfAbsent(name, () {
        order.add(name);
        return <String>[];
      });
      if (!sources.contains(item.sourceName)) {
        sources.add(item.sourceName);
      }
      entriesByName
          .putIfAbsent(name, () => [])
          .add(
            DuplicateCharacterEntry(
              sourceName: item.sourceName,
              role: entry.role,
              summary: entry.summary,
              need: entry.need,
              note: entry.note,
              referenceSummary: entry.referenceSummary,
            ),
          );
      entryCountByName[name] = (entryCountByName[name] ?? 0) + 1;
    }
  }
  return [
    for (final name in order)
      if ((entryCountByName[name] ?? 0) > 1)
        DuplicateCharacterGroup(
          name: name,
          sourceNames: List.unmodifiable(sourceNamesByName[name]!),
          entryCount: entryCountByName[name]!,
          entries: List.unmodifiable(entriesByName[name]!),
        ),
  ];
}

ParsedWorldEntry? _parseWorldTableRow({
  required List<String> header,
  required List<String> row,
  required int titleColumn,
  required String? sectionHeading,
}) {
  final rawTitle = _cellAt(row, titleColumn);
  if (rawTitle.isEmpty || _tablePlaceholderValue.hasMatch(rawTitle)) {
    return null;
  }
  final title = _cleanInlineMarkdown(rawTitle);
  if (title.isEmpty) return null;
  final summaryParts = <String>[];
  final extraLines = <String>[];
  var type = '';
  var location = '';
  var detail = '';
  var ruleSummary = '';
  var referenceSummary = '';

  for (var i = 0; i < header.length; i++) {
    if (i == titleColumn) continue;
    final label = header[i].trim();
    if (label.isEmpty) continue;
    final value = _cellAt(row, i);
    if (value.isEmpty || _tablePlaceholderValue.hasMatch(value)) continue;
    final normalized = label.replaceAll(RegExp(r'[\s*`：:]'), '').toLowerCase();
    if (RegExp(r'(分类|类型|type|category)').hasMatch(normalized)) {
      type = type.isEmpty ? value : '$type\n$value';
    } else if (RegExp(r'(地点|位置|所在地|location)').hasMatch(normalized)) {
      location = location.isEmpty ? value : '$location\n$value';
    } else if (RegExp(r'(规则|规则摘要|限制|rule)').hasMatch(normalized)) {
      ruleSummary = ruleSummary.isEmpty ? value : '$ruleSummary\n$value';
    } else if (RegExp(r'(详情|详细内容|详细|补充|detail)').hasMatch(normalized)) {
      detail = detail.isEmpty ? value : '$detail\n$value';
    } else if (RegExp(r'(引用摘要|参考摘要|reference)').hasMatch(normalized)) {
      referenceSummary = referenceSummary.isEmpty
          ? value
          : '$referenceSummary\n$value';
    } else if (RegExp(
      r'(简介|概述|概要|描述|内容|说明|summary|description)',
    ).hasMatch(normalized)) {
      summaryParts.add(value);
    } else {
      extraLines.add('- $label：$value');
    }
  }
  if (sectionHeading != null &&
      sectionHeading.trim().isNotEmpty &&
      !_isGenericCharacterSectionHeading(sectionHeading)) {
    extraLines.insert(0, '- 分组：${sectionHeading.trim()}');
  }
  if (extraLines.isNotEmpty) summaryParts.add(extraLines.join('\n'));
  return (
    title: title,
    summary: summaryParts.join('\n\n').trim(),
    type: type,
    location: location,
    detail: detail,
    ruleSummary: ruleSummary,
    referenceSummary: referenceSummary,
  );
}

List<ParsedWorldEntry> parseWorldEntries(
  String content, {
  required String fallbackTitle,
  int? declaredEntryLevel,
  String? singleEntryTitle,
}) {
  if (singleEntryTitle != null && singleEntryTitle.trim().isNotEmpty) {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return const <ParsedWorldEntry>[];
    return [_toWorldEntry(singleEntryTitle.trim(), trimmed, entryLevel: 2)];
  }
  final lines = content.replaceAll('\r\n', '\n').split('\n');
  final tables = _extractMarkdownTables(lines);
  final headings = <_HeadingLine>[
    for (var i = 0; i < lines.length; i++)
      if (_anyMarkdownHeading.firstMatch(lines[i].trim()) case final match?)
        _HeadingLine(
          level: match.group(1)!.length,
          title: _cleanInlineMarkdown(match.group(2)!),
          lineIndex: i,
        ),
  ];
  final entries = <({int lineIndex, int order, ParsedWorldEntry entry})>[];
  var order = 0;

  final worldTables = <_MarkdownTable>[];
  for (final table in tables) {
    final titleColumn = _findTableColumn(
      table.header,
      const ['名称', '标题', '地名', '设定名', '条目', '项目', '节点', 'title', 'name'],
      const ['名称', '标题', '地名', '设定名'],
    );
    if (titleColumn < 0) continue;
    var converted = false;
    for (final row in table.rows) {
      final parsed = _parseWorldTableRow(
        header: table.header,
        row: row,
        titleColumn: titleColumn,
        sectionHeading: table.sectionHeading,
      );
      if (parsed == null) continue;
      converted = true;
      entries.add((lineIndex: table.startLine, order: order++, entry: parsed));
    }
    if (converted) worldTables.add(table);
  }

  final h2 = headings
      .where(
        (heading) =>
            heading.level == 2 &&
            !_genericDocumentHeading.hasMatch(heading.title.trim()),
      )
      .toList();
  final h3 = headings.where((heading) => heading.level == 3).toList();
  int? entryLevel = declaredEntryLevel;
  if (entryLevel == null) {
    if (h2.isEmpty && h3.isEmpty) {
      entryLevel = null;
    } else if (h2.isEmpty) {
      entryLevel = 3;
    } else if (h3.isEmpty) {
      entryLevel = 2;
    } else {
      final fieldLikeCount = h3
          .where((heading) => _looksLikeWorldFieldHeading(heading.title))
          .length;
      entryLevel = fieldLikeCount * 2 > h3.length ? 2 : 3;
    }
  }

  final orphanSections = <({int lineIndex, String text})>[];
  var firstOrphanLine = lines.length;

  if (entryLevel != null) {
    final entryHeadings = <({int headingIndex, _HeadingLine heading})>[
      for (var i = 0; i < headings.length; i++)
        if (headings[i].level == entryLevel)
          (headingIndex: i, heading: headings[i]),
    ];
    final coveredLines = List<bool>.filled(lines.length, false);
    for (final entryHeading in entryHeadings) {
      final heading = entryHeading.heading;
      var endLine = lines.length;
      for (
        var next = entryHeading.headingIndex + 1;
        next < headings.length;
        next++
      ) {
        if (headings[next].level <= entryLevel) {
          endLine = headings[next].lineIndex;
          break;
        }
      }
      for (var line = heading.lineIndex; line < endLine; line++) {
        coveredLines[line] = true;
      }
      final contentStart = heading.lineIndex + 1;
      final hasWorldTable = worldTables.any(
        (table) => table.startLine >= contentStart && table.startLine < endLine,
      );
      final rawBody = _stripTableRangesFromLines(
        lines,
        worldTables,
        contentStart,
        endLine,
      );
      if (hasWorldTable) {
        if (rawBody.trim().isNotEmpty) {
          firstOrphanLine = firstOrphanLine < heading.lineIndex
              ? firstOrphanLine
              : heading.lineIndex;
          orphanSections.add((
            lineIndex: heading.lineIndex,
            text: '${'#' * entryLevel} ${heading.title}\n\n${rawBody.trim()}',
          ));
        }
        continue;
      }
      entries.add((
        lineIndex: heading.lineIndex,
        order: order++,
        entry: _toWorldEntry(
          heading.title,
          contentStart < endLine
              ? lines.sublist(contentStart, endLine).join('\n').trim()
              : '',
          entryLevel: entryLevel,
        ),
      ));
    }

    final tableLines = <int>{};
    for (final table in worldTables) {
      for (var line = table.startLine; line < table.endLine; line++) {
        tableLines.add(line);
      }
    }
    var sectionStartLine = -1;
    String? parentTitle;
    final bodyLines = <String>[];

    void flushOuterSection() {
      final body = bodyLines.join('\n').trim();
      bodyLines.clear();
      final title = parentTitle;
      parentTitle = null;
      final start = sectionStartLine;
      sectionStartLine = -1;
      if (body.isEmpty) return;
      orphanSections.add((
        lineIndex: start < 0 ? 0 : start,
        text: title == null ? body : '$title\n$body',
      ));
      if (firstOrphanLine > (start < 0 ? 0 : start)) {
        firstOrphanLine = start < 0 ? 0 : start;
      }
    }

    for (var i = 0; i < lines.length; i++) {
      if (coveredLines[i] || tableLines.contains(i)) continue;
      final rawLine = lines[i];
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) {
        if (bodyLines.isNotEmpty) bodyLines.add('');
        continue;
      }
      final headingMatch = _anyMarkdownHeading.firstMatch(trimmed);
      if (headingMatch != null) {
        flushOuterSection();
        final level = headingMatch.group(1)!.length;
        final title = _cleanInlineMarkdown(headingMatch.group(2)!);
        sectionStartLine = i;
        parentTitle =
            level >= 2 && !_genericDocumentHeading.hasMatch(title.trim())
            ? title
            : null;
        continue;
      }
      if (sectionStartLine < 0) sectionStartLine = i;
      bodyLines.add(rawLine.trimRight());
    }
    flushOuterSection();
  } else if (worldTables.isEmpty) {
    return [_toWorldEntry(fallbackTitle, content.trim(), entryLevel: 2)];
  } else {
    final remaining =
        _stripTableRangesFromLines(lines, worldTables, 0, lines.length)
            .split('\n')
            .where(
              (line) =>
                  line.trim().isNotEmpty &&
                  _anyMarkdownHeading.firstMatch(line.trim()) == null,
            )
            .join('\n')
            .trim();
    if (remaining.isNotEmpty) {
      orphanSections.add((lineIndex: 0, text: remaining));
      firstOrphanLine = 0;
    }
  }

  if (orphanSections.isNotEmpty) {
    orphanSections.sort((a, b) => a.lineIndex.compareTo(b.lineIndex));
    firstOrphanLine = firstOrphanLine < orphanSections.first.lineIndex
        ? firstOrphanLine
        : orphanSections.first.lineIndex;
    final title = fallbackTitle.trim().isEmpty ? '设定资料' : fallbackTitle.trim();
    entries.add((
      lineIndex: firstOrphanLine,
      order: order++,
      entry: _toWorldEntry(
        title,
        orphanSections.map((section) => section.text).join('\n\n'),
        entryLevel: 2,
      ),
    ));
  }

  if (entries.isEmpty) {
    return [_toWorldEntry(fallbackTitle, content.trim(), entryLevel: 2)];
  }
  entries.sort((a, b) {
    final line = a.lineIndex.compareTo(b.lineIndex);
    return line != 0 ? line : a.order.compareTo(b.order);
  });
  return [for (final item in entries) item.entry];
}

Future<ExternalImportResult> applyExternalImportPlan({
  required ExternalImportPlan plan,
  required AppWorkspaceStore workspaceStore,
  required AppDraftStore draftStore,
  QuickMarkStore? quickMarkStore,
  SubSceneStore? subSceneStore,
  DialogueSpeakerStore? dialogueSpeakerStore,
  ImportExportProgressCallback? onProgress,
}) async {
  await reportImportExportProgress(onProgress, '正在整理导入资料…');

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

  final allChapters = <ParsedChapter>[];
  for (final item in plan.items) {
    if (item.role == ImportedDocumentRole.manuscript) {
      allChapters.addAll(item.chapters);
    }
  }
  final chapterSummaries = _resolveOutlineChapterSummaries(
    outlineTexts: outlineTexts,
    detailedOutlineTexts: detailedOutlineTexts,
    chapters: allChapters,
  );

  final characterEntries = <ParsedCharacterEntry>[];
  final characterSupplements = <ParsedCharacterSupplement>[];
  for (final item in plan.items) {
    if (item.role != ImportedDocumentRole.characterSetting) continue;
    final parsed = parseCharacterDocument(
      item.content,
      fallbackName: item.fallbackName,
      declaredEntryLevel: item.declaredEntryLevel,
      singleEntryName: item.singleEntry ? item.fallbackName : null,
    );
    characterEntries.addAll(parsed.entries);
    characterSupplements.addAll(parsed.supplements);
  }
  final mergedCharacterEntries = _mergeChosenCharacterEntries(
    characterEntries,
    plan.mergeDuplicateCharacters,
  );

  final worldEntries = <ParsedWorldEntry>[];
  for (final item in plan.items) {
    if (item.role != ImportedDocumentRole.worldSetting &&
        item.role != ImportedDocumentRole.detailedOutline) {
      continue;
    }
    final isDetailed = item.role == ImportedDocumentRole.detailedOutline;
    final entries = parseWorldEntries(
      item.content,
      fallbackTitle: item.fallbackName,
      declaredEntryLevel: item.declaredEntryLevel,
      singleEntryTitle:
          item.singleEntry && item.role == ImportedDocumentRole.worldSetting
          ? item.fallbackName
          : null,
    );
    for (final entry in entries) {
      worldEntries.add((
        title: entry.title,
        summary: entry.summary,
        type: entry.type.isNotEmpty ? entry.type : (isDetailed ? '细纲' : '设定'),
        location: entry.location,
        detail: entry.detail,
        ruleSummary: entry.ruleSummary,
        referenceSummary: entry.referenceSummary,
      ));
    }
  }
  for (final supplement in characterSupplements) {
    worldEntries.add((
      title: supplement.title,
      summary: supplement.summary,
      type: '补充资料',
      location: '',
      detail: '',
      ruleSummary: '',
      referenceSummary: '',
    ));
  }

  final annotationTotal = quickMarkStore == null
      ? 0
      : plan.annotationScenes.fold<int>(
          0,
          (sum, bundle) => sum + bundle.annotations.length,
        );
  final workbenchTotal = (subSceneStore == null && dialogueSpeakerStore == null)
      ? 0
      : plan.workbenchScenes.fold<int>(
          0,
          (sum, bundle) =>
              sum +
              _workbenchBundleStepCount(
                bundle,
                includeSubScenes: subSceneStore != null,
                includeDialogueOverrides: dialogueSpeakerStore != null,
              ),
        );

  final totalSteps =
      1 +
      allChapters.length +
      mergedCharacterEntries.length +
      worldEntries.length +
      annotationTotal +
      workbenchTotal;
  final reportEvery = totalSteps <= 50 ? 1 : (totalSteps / 50).ceil();
  var completedSteps = 0;
  var lastReportedStep = -1;
  Future<void> reportStage(String message, {bool force = false}) async {
    if (onProgress == null) return;
    if (!force &&
        completedSteps - lastReportedStep < reportEvery &&
        completedSteps < totalSteps) {
      return;
    }
    lastReportedStep = completedSteps;
    await onProgress(
      ImportExportProgress(
        message: message,
        fraction: completedSteps / totalSteps,
      ),
    );
  }

  final project = workspaceStore.createProject(
    projectName: plan.bookTitle.trim().isEmpty ? '导入作品' : plan.bookTitle.trim(),
    genre: (extractedGenre != null && extractedGenre.isNotEmpty)
        ? extractedGenre
        : '长篇',
    summary: projectSummary,
  );

  final createdScenes = <SceneRecord>[];
  final createdBodies = <String>[];
  await reportStage(
    allChapters.isEmpty ? '正在整理作品资料…' : '正在导入正文（共 ${allChapters.length} 章）…',
    force: true,
  );
  for (var i = 0; i < allChapters.length; i++) {
    final chapter = allChapters[i];
    workspaceStore.createScene(
      chapter.title,
      chapterLabel: _chapterLabelFor(chapter, i),
      summary: chapterSummaries[i],
      selectNewScene: true,
    );
    final scene = workspaceStore.currentSceneOrNull;
    if (scene != null) {
      createdScenes.add(scene);
      createdBodies.add(chapter.body);
      draftStore.updateText(chapter.body);
    }
    completedSteps++;
    await reportStage('正在导入正文（${i + 1}/${allChapters.length} 章）…');
  }

  if (createdScenes.isNotEmpty) {
    final first = createdScenes.first;
    workspaceStore.updateCurrentScene(
      sceneId: first.id,
      recentLocation: first.displayLocation,
    );
  }

  await reportStage(
    '正在导入人物设定（共 ${mergedCharacterEntries.length} 张人物卡）…',
    force: true,
  );
  var characterCount = 0;
  for (var i = 0; i < mergedCharacterEntries.length; i++) {
    final entry = mergedCharacterEntries[mergedCharacterEntries.length - 1 - i];
    workspaceStore.createCharacter(
      name: entry.name,
      role: entry.role,
      note: entry.note,
      need: entry.need,
      summary: entry.summary,
      referenceSummary: entry.referenceSummary,
    );
    characterCount++;
    completedSteps++;
    await reportStage(
      '正在导入人物设定（${i + 1}/${mergedCharacterEntries.length} 张人物卡）…',
    );
  }

  await reportStage('正在导入细纲与设定资料（共 ${worldEntries.length} 条）…', force: true);
  var worldNodeCount = 0;
  for (var i = 0; i < worldEntries.length; i++) {
    final entry = worldEntries[worldEntries.length - 1 - i];
    final created = workspaceStore.createWorldNode(
      title: entry.title,
      type: entry.type,
      location: entry.location,
      detail: entry.detail,
      summary: entry.summary,
      ruleSummary: entry.ruleSummary,
      referenceSummary: entry.referenceSummary,
    );
    if (created != null) {
      worldNodeCount++;
    }
    completedSteps++;
    await reportStage('正在导入细纲与设定资料（${i + 1}/${worldEntries.length} 条）…');
  }

  var annotationCount = 0;
  var processedAnnotations = 0;
  if (quickMarkStore != null && plan.annotationScenes.isNotEmpty) {
    await reportStage('正在恢复批改标注（共 $annotationTotal 条）…', force: true);
    for (final bundle in plan.annotationScenes) {
      final sceneIndex = _findTargetScene(
        createdScenes,
        sceneTitle: bundle.sceneTitle,
        chapterLabel: bundle.chapterLabel,
      );
      if (sceneIndex == null || sceneIndex >= createdBodies.length) {
        processedAnnotations += bundle.annotations.length;
        completedSteps += bundle.annotations.length;
        await reportStage(
          '正在恢复批改标注（$processedAnnotations/$annotationTotal 条）…',
        );
        continue;
      }
      final scene = createdScenes[sceneIndex];
      final documentText = createdBodies[sceneIndex];
      final sceneScopeId = '${project.id}::${scene.id}';
      for (final record in bundle.annotations) {
        final range = _resolveTextRange(
          documentText,
          quotedText: record.quotedText,
          startOffset: record.startOffset,
          endOffset: record.endOffset,
        );
        if (range != null) {
          final category = QuickMarkCategory.values.byName(record.category);
          final status = QuickMarkStatus.values.byName(record.status);
          await quickMarkStore.importAnnotation(
            sceneScopeId: sceneScopeId,
            category: category,
            note: record.note,
            status: status,
            documentText: documentText,
            startOffset: range.$1,
            endOffset: range.$2,
            createdAtMs: record.createdAtMs,
            updatedAtMs: record.updatedAtMs,
          );
          annotationCount++;
        }
        processedAnnotations++;
        completedSteps++;
        await reportStage(
          '正在恢复批改标注（$processedAnnotations/$annotationTotal 条）…',
        );
      }
    }
  }

  var subSceneCount = 0;
  var reviewEntryCount = 0;
  var dialogueOverrideCount = 0;
  var processedWorkbenchSteps = 0;
  if ((subSceneStore != null || dialogueSpeakerStore != null) &&
      plan.workbenchScenes.isNotEmpty) {
    await reportStage('正在恢复分场、审阅记录与对白分类（共 $workbenchTotal 项）…', force: true);
    for (final bundle in plan.workbenchScenes) {
      final sceneIndex = _findTargetScene(
        createdScenes,
        sceneTitle: bundle.sceneTitle,
        chapterLabel: bundle.chapterLabel,
      );
      if (sceneIndex == null || sceneIndex >= createdBodies.length) {
        final skippedSteps = _workbenchBundleStepCount(
          bundle,
          includeSubScenes: subSceneStore != null,
          includeDialogueOverrides: dialogueSpeakerStore != null,
        );
        processedWorkbenchSteps += skippedSteps;
        completedSteps += skippedSteps;
        await reportStage(
          '正在恢复分场、审阅记录与对白分类（$processedWorkbenchSteps/$workbenchTotal 项）…',
        );
        continue;
      }
      final scene = createdScenes[sceneIndex];
      final documentText = createdBodies[sceneIndex];
      final sceneScopeId = '${project.id}::${scene.id}';
      if (subSceneStore != null) {
        for (final record in bundle.subScenes) {
          final recordSteps = 1 + record.reviews.length;
          final range = _resolveTextRange(
            documentText,
            quotedText: record.quotedText,
            startOffset: record.startOffset,
            endOffset: record.endOffset,
          );
          if (range == null) {
            processedWorkbenchSteps += recordSteps;
            completedSteps += recordSteps;
            await reportStage(
              '正在恢复分场、审阅记录与对白分类（$processedWorkbenchSteps/$workbenchTotal 项）…',
            );
            continue;
          }
          final subScene = await subSceneStore.importSubScene(
            sceneScopeId: sceneScopeId,
            title: record.title,
            documentText: documentText,
            startOffset: range.$1,
            endOffset: range.$2,
            createdAtMs: record.createdAtMs,
            updatedAtMs: record.updatedAtMs,
          );
          subSceneCount++;
          processedWorkbenchSteps++;
          completedSteps++;
          await reportStage(
            '正在恢复分场、审阅记录与对白分类（$processedWorkbenchSteps/$workbenchTotal 项）…',
          );
          for (final review in record.reviews) {
            await subSceneStore.importReviewEntry(
              sceneScopeId: sceneScopeId,
              subSceneId: subScene.id,
              category: _parseSubSceneReviewCategory(review.category),
              reviewer: review.reviewer,
              content: review.content,
              createdAtMs: review.createdAtMs,
              updatedAtMs: review.updatedAtMs,
            );
            reviewEntryCount++;
            processedWorkbenchSteps++;
            completedSteps++;
            await reportStage(
              '正在恢复分场、审阅记录与对白分类（$processedWorkbenchSteps/$workbenchTotal 项）…',
            );
          }
        }
      }
      if (dialogueSpeakerStore != null) {
        for (final record in bundle.dialogueOverrides) {
          final range = _resolveTextRange(
            documentText,
            quotedText: record.quotedText,
            startOffset: record.startOffset,
            endOffset: record.endOffset,
          );
          if (range != null) {
            await dialogueSpeakerStore.importOverride(
              sceneScopeId: sceneScopeId,
              documentText: documentText,
              startOffset: range.$1,
              endOffset: range.$2,
              speakerName: record.speakerName,
              classification: _parseDialogueClassification(
                record.classification,
              ),
              updatedAtMs: record.updatedAtMs,
            );
            dialogueOverrideCount++;
          }
          processedWorkbenchSteps++;
          completedSteps++;
          await reportStage(
            '正在恢复分场、审阅记录与对白分类（$processedWorkbenchSteps/$workbenchTotal 项）…',
          );
        }
      }
    }
  }

  await reportStage('正在保存导入结果…', force: true);
  await Future.wait([
    draftStore.flushPersistence(),
    workspaceStore.flushPersistence(),
  ]);
  return ExternalImportResult(
    project: project,
    chapterCount: createdScenes.length,
    characterCount: characterCount,
    worldNodeCount: worldNodeCount,
    annotationCount: annotationCount,
    subSceneCount: subSceneCount,
    reviewEntryCount: reviewEntryCount,
    dialogueOverrideCount: dialogueOverrideCount,
  );
}

int _workbenchBundleStepCount(
  ImportedSceneWorkbenchData bundle, {
  required bool includeSubScenes,
  required bool includeDialogueOverrides,
}) {
  var steps = 0;
  if (includeSubScenes) {
    for (final subScene in bundle.subScenes) {
      steps += 1 + subScene.reviews.length;
    }
  }
  if (includeDialogueOverrides) {
    steps += bundle.dialogueOverrides.length;
  }
  return steps;
}

bool _isSubSceneReviewCategoryWire(String value) =>
    _tryParseSubSceneReviewCategory(value) != null;

SubSceneReviewCategory _parseSubSceneReviewCategory(String value) =>
    _tryParseSubSceneReviewCategory(value) ??
    (throw FormatException('未知分场审阅分类：$value'));

SubSceneReviewCategory? _tryParseSubSceneReviewCategory(String value) {
  return switch (value) {
    'sentenceChinese' => SubSceneReviewCategory.sentenceChinese,
    'dialogue' => SubSceneReviewCategory.dialogue,
    'action' => SubSceneReviewCategory.action,
    'firstReading' => SubSceneReviewCategory.firstReading,
    'modelOpinion' => SubSceneReviewCategory.modelOpinion,
    _ => null,
  };
}

bool _isDialogueClassificationWire(String value) =>
    _tryParseDialogueClassification(value) != null;

DialogueClassification _parseDialogueClassification(String value) =>
    _tryParseDialogueClassification(value) ??
    (throw FormatException('未知对白分类：$value'));

DialogueClassification? _tryParseDialogueClassification(String value) {
  return switch (value) {
    'spoken' => DialogueClassification.spoken,
    'monologue' => DialogueClassification.monologue,
    'written' => DialogueClassification.written,
    'quoteOrTerm' => DialogueClassification.quoteOrTerm,
    'excluded' => DialogueClassification.excluded,
    _ => null,
  };
}

int? _findTargetScene(
  List<SceneRecord> scenes, {
  required String sceneTitle,
  required String chapterLabel,
}) {
  final title = sceneTitle.trim();
  final label = chapterLabel.trim();
  if (title.isNotEmpty) {
    for (var i = 0; i < scenes.length; i++) {
      if (scenes[i].title.trim() == title &&
          (label.isEmpty || scenes[i].chapterLabel.trim() == label)) {
        return i;
      }
    }
    for (var i = 0; i < scenes.length; i++) {
      if (scenes[i].title.trim() == title) return i;
    }
  }
  return null;
}

(int, int)? _resolveTextRange(
  String documentText, {
  required String quotedText,
  required int startOffset,
  required int endOffset,
}) {
  if (quotedText.isEmpty) return null;
  if (startOffset >= 0 &&
      endOffset <= documentText.length &&
      startOffset < endOffset &&
      documentText.substring(startOffset, endOffset) == quotedText) {
    return (startOffset, endOffset);
  }
  final found = documentText.indexOf(quotedText);
  if (found < 0) return null;
  return (found, found + quotedText.length);
}

List<ParsedCharacterEntry> _mergeChosenCharacterEntries(
  List<ParsedCharacterEntry> entries,
  Set<String> mergeNames,
) {
  if (mergeNames.isEmpty) return entries;
  final selectedNames = {for (final name in mergeNames) name.trim()};
  final grouped = <String, List<ParsedCharacterEntry>>{};
  for (final entry in entries) {
    final name = entry.name.trim();
    if (!selectedNames.contains(name)) continue;
    grouped.putIfAbsent(name, () => []).add(entry);
  }
  final result = <ParsedCharacterEntry>[];
  final emitted = <String>{};
  for (final entry in entries) {
    final name = entry.name.trim();
    final group = grouped[name];
    if (group == null) {
      result.add(entry);
    } else if (emitted.add(name)) {
      result.add(_mergeCharacterEntries(group));
    }
  }
  return result;
}

ParsedCharacterEntry _mergeCharacterEntries(
  List<ParsedCharacterEntry> entries,
) {
  String joinField(
    String Function(ParsedCharacterEntry entry) read, {
    String separator = '\n',
  }) {
    final parts = <String>[];
    final seen = <String>{};
    for (final entry in entries) {
      final value = read(entry).trim();
      if (value.isEmpty || !seen.add(value)) continue;
      parts.add(value);
    }
    return parts.join(separator);
  }

  return (
    name: entries.first.name.trim(),
    summary: joinField((entry) => entry.summary, separator: '\n\n'),
    role: joinField((entry) => entry.role),
    need: joinField((entry) => entry.need),
    note: joinField((entry) => entry.note),
    referenceSummary: joinField((entry) => entry.referenceSummary),
  );
}

String _chapterLabelFor(ParsedChapter chapter, int index) {
  final parsed = _parseChapterHeading(chapter.title);
  if (parsed != null) {
    final unit = parsed.$2 == '卷' ? '卷' : '章';
    return '第 ${parsed.$1} $unit';
  }
  return '第 ${index + 1} 章';
}

(int, String)? _parseChapterHeading(String rawTitle) {
  final trimmed = rawTitle.trim();
  final chineseMatch = RegExp(
    r'^第[ \t　]*([零〇○一二两三四五六七八九十百千万0-9]+)[ \t　]*([章回节卷])',
  ).firstMatch(trimmed);
  if (chineseMatch != null) {
    final rawNumber = chineseMatch.group(1)!.replaceAll('○', '〇');
    final value = RegExp(r'^\d+$').hasMatch(rawNumber)
        ? int.tryParse(rawNumber)
        : parseChineseNumeral(rawNumber);
    if (value != null) return (value, chineseMatch.group(2)!);
  }
  final englishMatch = RegExp(
    r'^Chapter[ \t]+(\d+|[IVXLCDM]+)(?=$|[ \t:.\-\]])',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (englishMatch != null) {
    final rawNumber = englishMatch.group(1)!;
    final value = RegExp(r'^\d+$').hasMatch(rawNumber)
        ? int.tryParse(rawNumber)
        : _parseRomanNumeral(rawNumber);
    if (value != null) return (value, '章');
  }
  return null;
}

int? _parseRomanNumeral(String raw) {
  if (raw.isEmpty) return null;
  const values = <String, int>{
    'I': 1,
    'V': 5,
    'X': 10,
    'L': 50,
    'C': 100,
    'D': 500,
    'M': 1000,
  };
  final upper = raw.toUpperCase();
  var total = 0;
  var previous = 0;
  for (var i = upper.length - 1; i >= 0; i--) {
    final value = values[upper[i]];
    if (value == null) return null;
    if (value < previous) {
      total -= value;
    } else {
      total += value;
      previous = value;
    }
  }
  return total > 0 ? total : null;
}

int? _chapterNumberFromTitle(String rawTitle) =>
    _parseChapterHeading(rawTitle)?.$1;

String _chapterTitleBody(String rawTitle) {
  final trimmed = rawTitle.trim();
  final match = RegExp(
    r'^第[ \t　]*[零〇○一二两三四五六七八九十百千万0-9]+[ \t　]*[章回节卷][ \t　:：·—\-_]*',
  ).firstMatch(trimmed);
  if (match != null) return trimmed.substring(match.end).trim();
  final english = RegExp(
    r'^Chapter[ \t]+(?:\d+|[IVXLCDM]+)(?=$|[ \t:.\-\]])(?:[ \t:.\-]*\])?',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (english != null) return trimmed.substring(english.end).trim();
  return trimmed;
}

String _intToChineseNumeral(int value) {
  const digits = ['零', '一', '二', '三', '四', '五', '六', '七', '八', '九'];
  if (value <= 0) return '零';
  if (value < 10) return digits[value];
  if (value < 20) {
    final rest = value % 10;
    return '十${rest == 0 ? '' : digits[rest]}';
  }
  if (value < 100) {
    final tens = value ~/ 10;
    final rest = value % 10;
    return '${digits[tens]}十${rest == 0 ? '' : digits[rest]}';
  }
  if (value < 1000) {
    final hundreds = value ~/ 100;
    final rest = value % 100;
    if (rest == 0) return '${digits[hundreds]}百';
    final restText = rest < 10
        ? '零${digits[rest]}'
        : (rest < 20
              ? '一十${rest == 10 ? '' : digits[rest % 10]}'
              : _intToChineseNumeral(rest));
    return '${digits[hundreds]}百$restText';
  }
  if (value < 10000) {
    final thousands = value ~/ 1000;
    final rest = value % 1000;
    if (rest == 0) return '${digits[thousands]}千';
    final restText = rest < 100
        ? '零${_intToChineseNumeral(rest)}'
        : _intToChineseNumeral(rest);
    return '${digits[thousands]}千$restText';
  }
  return value.toString();
}

List<String> _resolveOutlineChapterSummaries({
  required List<String> outlineTexts,
  required List<String> detailedOutlineTexts,
  required List<ParsedChapter> chapters,
}) {
  if (chapters.isEmpty) return const [];
  final catalogEntries = <String>[];
  for (final outline in outlineTexts) {
    catalogEntries.addAll(_parseOutlineCatalogEntries(outline));
  }
  final structuredEntries = <String>[
    for (final outline in outlineTexts)
      ..._parseStructuredOutlineEntries(outline),
    for (final detail in detailedOutlineTexts)
      ..._parseStructuredOutlineEntries(detail),
  ];
  final catalogKeys = {for (final entry in catalogEntries) entry.trim()};
  final entries = <String>[
    ...catalogEntries,
    for (final entry in structuredEntries)
      if (!catalogKeys.contains(entry.trim())) entry,
  ];
  if (entries.isEmpty) {
    return List<String>.filled(chapters.length, '');
  }
  final remaining = List<int>.generate(entries.length, (i) => i);
  final resolved = List<String>.filled(chapters.length, '');
  final matchedChapter = List<bool>.filled(chapters.length, false);
  for (var i = 0; i < chapters.length; i++) {
    final chapter = chapters[i];
    final candidates = _outlineChapterHeadingCandidates(
      chapterNumber: _chapterNumberFromTitle(chapter.title) ?? i + 1,
      rawTitle: chapter.title,
    );
    for (var j = 0; j < remaining.length; j++) {
      final entryIndex = remaining[j];
      final parsed = _matchOutlineEntryByHeading(
        entries[entryIndex],
        candidates,
      );
      if (parsed != null && parsed.trim().isNotEmpty) {
        resolved[i] = parsed.trim();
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

final _outlineChapterEntryStart = RegExp(
  r'^(?:第\s*[零〇一二两三四五六七八九十百千万0-9]+\s*[章回节卷]|Chapter\s+\d+)',
  caseSensitive: false,
);

List<String> _parseStructuredOutlineEntries(String outlineText) {
  final normalized = outlineText.replaceAll('\r\n', '\n');
  final lines = normalized.split('\n');
  final entries = <String>[];
  var inCatalog = false;

  for (var i = 0; i < lines.length; i++) {
    final trimmed = lines[i].trim();
    final headingMatch = RegExp(r'^(#{1,6})\s+(.+?)\s*$').firstMatch(trimmed);
    if (headingMatch != null) {
      final level = headingMatch.group(1)!.length;
      final heading = _cleanInlineMarkdown(headingMatch.group(2)!);
      inCatalog = heading == '章节目录';
      if (level < 2 || heading == '章节目录') continue;
      final bodyLines = <String>[];
      for (var j = i + 1; j < lines.length; j++) {
        final candidate = RegExp(
          r'^(#{1,6})\s+(.+?)\s*$',
        ).firstMatch(lines[j].trim());
        if (candidate != null && candidate.group(1)!.length <= level) break;
        bodyLines.add(lines[j]);
      }
      final body = bodyLines.join('\n').trim();
      if (body.isNotEmpty) {
        entries.add('$heading：$body');
      }
      continue;
    }
    final bulletMatch = RegExp(
      r'^(?:[-*+]|\d+[.、])\s+(.*)$',
    ).firstMatch(trimmed);
    if (bulletMatch != null &&
        !inCatalog &&
        _outlineChapterEntryStart.hasMatch(bulletMatch.group(1)!.trim())) {
      final content = bulletMatch.group(1)!.trim();
      final continuation = <String>[];
      var j = i + 1;
      while (j < lines.length) {
        final next = lines[j].trim();
        if (next.isEmpty) break;
        if (RegExp(r'^(?:#{1,6}\s+|[-*+]\s+|\d+[.、]\s+)').hasMatch(next)) break;
        continuation.add(next);
        j++;
      }
      if (continuation.isNotEmpty) {
        entries.add('$content：${continuation.join('\n')}');
      } else {
        entries.add(content);
      }
      i = j - 1;
    }
  }

  for (final table in _extractMarkdownTables(lines)) {
    final chapterColumn = _findTableColumn(
      table.header,
      const ['章节', '章', '章名', '章节名', '章节标题', '标题', 'chapter'],
      const ['章节', '章名'],
    );
    if (chapterColumn < 0) continue;
    final titleColumn = _findTableColumn(
      table.header,
      const ['标题', '章名', '章节标题', 'title'],
      const ['标题', '章名'],
    );
    for (final row in table.rows) {
      var chapterCell = _cellAt(row, chapterColumn);
      if (chapterCell.isEmpty) continue;
      if (!_outlineChapterEntryStart.hasMatch(chapterCell)) continue;
      if (titleColumn >= 0 &&
          titleColumn != chapterColumn &&
          RegExp(
            r'^第\s*[零〇一二两三四五六七八九十百千万0-9]+\s*[章回节卷]\s*$',
          ).hasMatch(chapterCell)) {
        final titleCell = _cellAt(row, titleColumn);
        if (titleCell.isNotEmpty) chapterCell = '$chapterCell $titleCell';
      }
      final summaryParts = <String>[];
      for (var c = 0; c < table.header.length; c++) {
        if (c == chapterColumn || c == titleColumn) continue;
        final value = _cellAt(row, c);
        if (value.isEmpty || _tablePlaceholderValue.hasMatch(value)) continue;
        final header = table.header[c].trim();
        summaryParts.add(header.isEmpty ? value : '$header：$value');
      }
      entries.add(
        summaryParts.isEmpty
            ? chapterCell
            : '$chapterCell：${summaryParts.join('\n')}',
      );
    }
  }

  return entries;
}

List<String> _outlineChapterHeadingCandidates({
  required int chapterNumber,
  required String rawTitle,
}) {
  final trimmed = rawTitle.trim();
  final candidates = <String>{trimmed};
  final body = _chapterTitleBody(trimmed);
  final number = _chapterNumberFromTitle(trimmed) ?? chapterNumber;
  final padded = number.toString().padLeft(2, '0');
  final chinese = _intToChineseNumeral(number);
  final prefixes = <String>{
    '第$number章',
    '第$padded章',
    '第$chinese章',
    '第 $number 章',
  };
  for (final prefix in prefixes) {
    candidates.add(prefix);
    if (body.isNotEmpty && body != trimmed) {
      candidates.add('$prefix $body');
      candidates.add('$prefix$body');
    }
    if (trimmed.startsWith('第') ||
        trimmed.toLowerCase().startsWith('chapter')) {
      candidates.add('$prefix $trimmed');
    }
  }
  if (body.isNotEmpty && body != trimmed) {
    candidates.add(body);
  }
  return candidates.toList();
}

String? _matchOutlineEntryByHeading(String entry, List<String> candidates) {
  final trimmed = entry.trim();
  for (final candidate in candidates) {
    if (candidate.isEmpty) continue;
    if (trimmed == candidate) return '';
    for (final sep in const ['：', ':', '\n']) {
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

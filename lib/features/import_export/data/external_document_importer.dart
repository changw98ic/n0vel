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
import '../../workbench/domain/review_anchor.dart';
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
  const ParsedChapter({
    required this.title,
    required this.body,
    this.volumeTitle = '',
    this.chapterLabel = '',
    this.sourcePath = '',
  });

  final String title;
  final String body;
  final String volumeTitle;
  final String chapterLabel;
  final String sourcePath;
}

/// 正文开头疑似目录条目的检查结果，供导入预览确认。
class ManuscriptTocInfo {
  const ManuscriptTocInfo({
    this.skippedTocTitles = const [],
    this.ambiguousLeadingTitles = const [],
  });

  static const empty = ManuscriptTocInfo();

  /// 开头空条目中能在正文找到同名章节、默认按目录跳过的标题。
  final List<String> skippedTocTitles;

  /// 开头空条目中无法确认是目录还是作者故意留空的标题，默认保留。
  final List<String> ambiguousLeadingTitles;

  bool get hasSkippedToc => skippedTocTitles.isNotEmpty;
  bool get hasAmbiguousLeading => ambiguousLeadingTitles.isNotEmpty;
}

class ImportedDocumentStructure {
  const ImportedDocumentStructure({
    required this.role,
    required this.entryLevel,
    this.path = '',
    this.chapterOrder,
    this.volumeTitle = '',
    this.chapterLabel = '',
    this.title = '',
  });

  final ImportedDocumentRole role;
  final int entryLevel;
  final String path;
  final int? chapterOrder;
  final String volumeTitle;
  final String chapterLabel;
  final String title;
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
    this.volumeTitle = '',
    this.keepSkippedTocChapters = false,
    this.skipAmbiguousLeadingTocChapters = false,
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

  /// 分卷目录或导出记录提供的卷名，仅正文文件有值。
  final String volumeTitle;

  /// 作者在预览中确认保留默认跳过的目录条目为章节。
  final bool keepSkippedTocChapters;

  /// 作者在预览中确认跳过开头无法区分的空章节。
  final bool skipAmbiguousLeadingTocChapters;

  int get charCount => countEffectiveWords(content);

  String get fallbackName {
    final title = preferredTitle?.trim();
    return title == null || title.isEmpty ? _stripExtension(sourceName) : title;
  }

  ({List<ParsedChapter> chapters, ManuscriptTocInfo tocInfo})
  _splitManuscriptContent() {
    return splitManuscriptChaptersDetailed(
      content,
      fallbackTitle: fallbackName,
      keepSkippedTocChapters: keepSkippedTocChapters,
      skipAmbiguousLeadingTocChapters: skipAmbiguousLeadingTocChapters,
    );
  }

  ManuscriptTocInfo get manuscriptTocInfo {
    if (role != ImportedDocumentRole.manuscript || _exportedChapter != null) {
      return ManuscriptTocInfo.empty;
    }
    return _splitManuscriptContent().tocInfo;
  }

  List<ParsedChapter> get chapters {
    if (role != ImportedDocumentRole.manuscript) return const [];
    final itemVolume = volumeTitle.trim();
    if (_exportedChapter case final chapter?) {
      return [
        itemVolume.isEmpty || chapter.volumeTitle.trim().isNotEmpty
            ? chapter
            : ParsedChapter(
                title: chapter.title,
                body: chapter.body,
                volumeTitle: itemVolume,
                chapterLabel: chapter.chapterLabel,
                sourcePath: chapter.sourcePath,
              ),
      ];
    }
    final split = _splitManuscriptContent().chapters;
    if (itemVolume.isEmpty) return split;
    return [
      for (final chapter in split)
        chapter.volumeTitle.trim().isEmpty
            ? ParsedChapter(
                title: chapter.title,
                body: chapter.body,
                volumeTitle: itemVolume,
                chapterLabel: chapter.chapterLabel,
                sourcePath: chapter.sourcePath,
              )
            : chapter,
    ];
  }

  ImportedDocumentItem copyWith({
    ImportedDocumentRole? role,
    String? volumeTitle,
    bool? keepSkippedTocChapters,
    bool? skipAmbiguousLeadingTocChapters,
  }) {
    return ImportedDocumentItem(
      sourceName: sourceName,
      content: content,
      role: role ?? this.role,
      exportedChapter: _exportedChapter,
      declaredEntryLevel: declaredEntryLevel,
      declaredChapterOrder: declaredChapterOrder,
      preferredTitle: preferredTitle,
      singleEntry: singleEntry,
      volumeTitle: volumeTitle ?? this.volumeTitle,
      keepSkippedTocChapters:
          keepSkippedTocChapters ?? this.keepSkippedTocChapters,
      skipAmbiguousLeadingTocChapters:
          skipAmbiguousLeadingTocChapters ??
          this.skipAmbiguousLeadingTocChapters,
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
    required this.offsetReliable,
    this.resolvedQuotedText,
    this.resolvedStartOffset,
    this.resolvedEndOffset,
  });

  final String category;
  final String note;
  final String status;
  final String quotedText;
  final int startOffset;
  final int endOffset;
  final int createdAtMs;
  final int updatedAtMs;
  final bool offsetReliable;
  final String? resolvedQuotedText;
  final int? resolvedStartOffset;
  final int? resolvedEndOffset;

  bool get hasResolvedSpan =>
      resolvedQuotedText != null &&
      resolvedStartOffset != null &&
      resolvedEndOffset != null;

  Map<String, Object?> toJson() => {
    'category': category,
    'note': note,
    'status': status,
    'quotedText': quotedText,
    'startOffset': startOffset,
    'endOffset': endOffset,
    'offsetReliable': offsetReliable,
    if (resolvedQuotedText != null) 'resolvedQuotedText': resolvedQuotedText,
    if (resolvedStartOffset != null) 'resolvedStartOffset': resolvedStartOffset,
    if (resolvedEndOffset != null) 'resolvedEndOffset': resolvedEndOffset,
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
    final rawOffsetReliable = raw['offsetReliable'];
    final resolvedQuotedText = raw['resolvedQuotedText'];
    final resolvedStartOffset = raw['resolvedStartOffset'];
    final resolvedEndOffset = raw['resolvedEndOffset'];
    if (category is! String ||
        note is! String ||
        status is! String ||
        quotedText is! String ||
        startOffset is! int ||
        endOffset is! int ||
        createdAtMs is! int ||
        updatedAtMs is! int ||
        rawOffsetReliable is! bool) {
      throw const FormatException('批注条目字段缺失');
    }
    if (resolvedQuotedText != null && resolvedQuotedText is! String) {
      throw const FormatException('批注最终文字格式错误');
    }
    if ((resolvedStartOffset == null) != (resolvedEndOffset == null)) {
      throw const FormatException('批注最终位置不完整');
    }
    if (resolvedStartOffset != null &&
        (resolvedQuotedText == null ||
            resolvedStartOffset is! int ||
            resolvedEndOffset is! int)) {
      throw const FormatException('批注最终位置字段缺失');
    }
    if (!QuickMarkCategory.values.any((item) => item.name == category) ||
        !QuickMarkStatus.values.any((item) => item.name == status) ||
        startOffset < 0 ||
        endOffset < startOffset) {
      throw const FormatException('批注条目取值无效');
    }
    if (resolvedStartOffset != null) {
      final finalText = resolvedQuotedText as String;
      final finalStart = resolvedStartOffset as int;
      final finalEnd = resolvedEndOffset as int;
      if (finalStart < 0 ||
          finalEnd < finalStart ||
          finalEnd - finalStart != finalText.length) {
        throw const FormatException('批注最终位置取值无效');
      }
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
      offsetReliable: rawOffsetReliable,
      resolvedQuotedText: resolvedQuotedText as String?,
      resolvedStartOffset: resolvedStartOffset as int?,
      resolvedEndOffset: resolvedEndOffset as int?,
    );
  }
}

class ImportedSceneAnnotations {
  const ImportedSceneAnnotations({
    required this.sceneTitle,
    required this.chapterLabel,
    required this.annotations,
    required this.manuscriptPath,
    this.volumeTitle = '',
  });

  final String sceneTitle;
  final String chapterLabel;
  final List<ImportedAnnotationRecord> annotations;
  final String volumeTitle;
  final String manuscriptPath;

  Map<String, Object?> toJson() => {
    'sceneTitle': sceneTitle,
    'chapterLabel': chapterLabel,
    'volumeTitle': volumeTitle,
    'manuscriptPath': manuscriptPath,
    'annotations': [for (final annotation in annotations) annotation.toJson()],
  };

  static ImportedSceneAnnotations fromJson(Object? raw) {
    final header = _parseSceneHeader(raw);
    return ImportedSceneAnnotations(
      sceneTitle: header.sceneTitle,
      chapterLabel: header.chapterLabel,
      volumeTitle: header.volumeTitle,
      manuscriptPath: header.manuscriptPath,
      annotations: [
        for (final annotation in header.annotations)
          ImportedAnnotationRecord.fromJson(annotation),
      ],
    );
  }

  static ({ImportedSceneAnnotations scene, int invalidAnnotationCount})
  parseLenient(Object? raw) {
    final header = _parseSceneHeader(raw);
    final records = <ImportedAnnotationRecord>[];
    var invalidAnnotationCount = 0;
    for (final annotation in header.annotations) {
      try {
        records.add(ImportedAnnotationRecord.fromJson(annotation));
      } on FormatException {
        invalidAnnotationCount++;
      }
    }
    return (
      scene: ImportedSceneAnnotations(
        sceneTitle: header.sceneTitle,
        chapterLabel: header.chapterLabel,
        volumeTitle: header.volumeTitle,
        manuscriptPath: header.manuscriptPath,
        annotations: records,
      ),
      invalidAnnotationCount: invalidAnnotationCount,
    );
  }

  static ({
    String sceneTitle,
    String chapterLabel,
    String volumeTitle,
    String manuscriptPath,
    List<Object?> annotations,
  })
  _parseSceneHeader(Object? raw) {
    if (raw is! Map) throw const FormatException('场景批注格式错误');
    final sceneTitle = raw['sceneTitle'];
    final chapterLabel = raw['chapterLabel'];
    final volumeTitle = raw['volumeTitle'];
    final manuscriptPath = raw['manuscriptPath'];
    final annotations = raw['annotations'];
    if (sceneTitle is! String ||
        chapterLabel is! String ||
        volumeTitle is! String ||
        manuscriptPath is! String ||
        manuscriptPath.trim().isEmpty ||
        annotations is! List) {
      throw const FormatException('场景批注字段缺失');
    }
    return (
      sceneTitle: sceneTitle,
      chapterLabel: chapterLabel,
      volumeTitle: volumeTitle,
      manuscriptPath: manuscriptPath.trim(),
      annotations: List<Object?>.from(annotations),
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

class ImportedTextRangeCandidate {
  const ImportedTextRangeCandidate({
    required this.startOffset,
    required this.endOffset,
    required this.snippet,
  });

  final int startOffset;
  final int endOffset;
  final String snippet;
}

class ImportedTextRangeInspection {
  const ImportedTextRangeInspection({
    this.exactStart,
    this.exactEnd,
    this.candidates = const [],
  });

  final int? exactStart;
  final int? exactEnd;
  final List<ImportedTextRangeCandidate> candidates;

  bool get isExact => exactStart != null && exactEnd != null;
}

class ImportedAnnotationPlacementPrompt {
  const ImportedAnnotationPlacementPrompt({
    required this.key,
    required this.sceneTitle,
    required this.chapterLabel,
    required this.volumeTitle,
    required this.note,
    required this.quotedText,
    required this.candidates,
  });

  final String key;
  final String sceneTitle;
  final String chapterLabel;
  final String volumeTitle;
  final String note;
  final String quotedText;
  final List<ImportedTextRangeCandidate> candidates;
}

String importedAnnotationPlacementKey(int bundleIndex, int annotationIndex) =>
    '$bundleIndex:$annotationIndex';

class ImportedSceneWorkbenchData {
  const ImportedSceneWorkbenchData({
    required this.sceneTitle,
    required this.chapterLabel,
    required this.subScenes,
    required this.dialogueOverrides,
    required this.manuscriptPath,
    this.volumeTitle = '',
  });

  final String sceneTitle;
  final String chapterLabel;
  final List<ImportedSubSceneRecord> subScenes;
  final List<ImportedDialogueOverrideRecord> dialogueOverrides;
  final String volumeTitle;
  final String manuscriptPath;

  Map<String, Object?> toJson() => {
    'sceneTitle': sceneTitle,
    'chapterLabel': chapterLabel,
    'volumeTitle': volumeTitle,
    'manuscriptPath': manuscriptPath,
    'subScenes': [for (final subScene in subScenes) subScene.toJson()],
    'dialogueOverrides': [
      for (final override in dialogueOverrides) override.toJson(),
    ],
  };

  static ImportedSceneWorkbenchData fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('工作台记录场景格式错误');
    final sceneTitle = raw['sceneTitle'];
    final chapterLabel = raw['chapterLabel'];
    final volumeTitle = raw['volumeTitle'];
    final manuscriptPath = raw['manuscriptPath'];
    final subScenes = raw['subScenes'];
    final dialogueOverrides = raw['dialogueOverrides'];
    if (sceneTitle is! String ||
        chapterLabel is! String ||
        volumeTitle is! String ||
        manuscriptPath is! String ||
        manuscriptPath.trim().isEmpty ||
        subScenes is! List ||
        dialogueOverrides is! List) {
      throw const FormatException('工作台记录场景字段缺失');
    }
    return ImportedSceneWorkbenchData(
      sceneTitle: sceneTitle,
      chapterLabel: chapterLabel,
      volumeTitle: volumeTitle,
      manuscriptPath: manuscriptPath.trim(),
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

class ImportedWorldNodeRef {
  const ImportedWorldNodeRef({
    required this.title,
    required this.type,
    this.occurrence = 0,
  });

  final String title;
  final String type;
  final int occurrence;

  Map<String, Object?> toJson() => {
    'title': title,
    'type': type,
    'occurrence': occurrence,
  };

  static ImportedWorldNodeRef fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('世界节点引用格式错误');
    final title = raw['title'];
    final type = raw['type'];
    final occurrence = raw['occurrence'];
    if (title is! String ||
        type is! String ||
        occurrence is! int ||
        occurrence < 0) {
      throw const FormatException('世界节点引用字段缺失');
    }
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      throw const FormatException('世界节点引用取值无效');
    }
    return ImportedWorldNodeRef(
      title: trimmedTitle,
      type: type.trim(),
      occurrence: occurrence,
    );
  }
}

class ImportedSceneOutlineState {
  const ImportedSceneOutlineState({
    required this.sceneTitle,
    required this.chapterLabel,
    required this.manuscriptPath,
    this.volumeTitle = '',
    this.pinnedOutlineNode,
    this.linkedWorldNodes = const [],
  });

  final String sceneTitle;
  final String chapterLabel;
  final String volumeTitle;
  final String manuscriptPath;
  final ImportedWorldNodeRef? pinnedOutlineNode;
  final List<ImportedWorldNodeRef> linkedWorldNodes;

  Map<String, Object?> toJson() => {
    'sceneTitle': sceneTitle,
    'chapterLabel': chapterLabel,
    'volumeTitle': volumeTitle,
    'manuscriptPath': manuscriptPath,
    'pinnedOutlineNode': pinnedOutlineNode?.toJson(),
    'linkedWorldNodes': [for (final node in linkedWorldNodes) node.toJson()],
  };

  static ImportedSceneOutlineState fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('场景关联状态格式错误');
    final sceneTitle = raw['sceneTitle'];
    final chapterLabel = raw['chapterLabel'];
    final volumeTitle = raw['volumeTitle'];
    final manuscriptPath = raw['manuscriptPath'];
    final rawPinned = raw['pinnedOutlineNode'];
    final rawLinked = raw['linkedWorldNodes'];
    if (sceneTitle is! String ||
        chapterLabel is! String ||
        volumeTitle is! String ||
        manuscriptPath is! String ||
        manuscriptPath.trim().isEmpty ||
        rawLinked is! List) {
      throw const FormatException('场景关联状态字段缺失');
    }
    return ImportedSceneOutlineState(
      sceneTitle: sceneTitle,
      chapterLabel: chapterLabel,
      volumeTitle: volumeTitle,
      manuscriptPath: manuscriptPath.trim(),
      pinnedOutlineNode: rawPinned == null
          ? null
          : ImportedWorldNodeRef.fromJson(rawPinned),
      linkedWorldNodes: [
        for (final node in rawLinked) ImportedWorldNodeRef.fromJson(node),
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
    this.sceneOutlineStates = const [],
    this.invalidAnnotationCount = 0,
    this.invalidSubSceneCount = 0,
    this.invalidReviewEntryCount = 0,
    this.invalidDialogueOverrideCount = 0,
    this.unresolvedStructureCount = 0,
    this.mergeDuplicateCharacters = const {},
    this.annotationPlacementSelections = const {},
  });

  final String bookTitle;
  final List<ImportedDocumentItem> items;
  final List<String> unreadableFiles;
  final List<ImportedSceneAnnotations> annotationScenes;
  final List<ImportedSceneWorkbenchData> workbenchScenes;
  final List<ImportedSceneOutlineState> sceneOutlineStates;
  final int invalidAnnotationCount;
  final int invalidSubSceneCount;
  final int invalidReviewEntryCount;
  final int invalidDialogueOverrideCount;
  final int unresolvedStructureCount;
  final Set<String> mergeDuplicateCharacters;

  final Map<String, int?> annotationPlacementSelections;

  ExternalImportPlan copyWith({
    String? bookTitle,
    List<ImportedDocumentItem>? items,
    List<String>? unreadableFiles,
    List<ImportedSceneAnnotations>? annotationScenes,
    List<ImportedSceneWorkbenchData>? workbenchScenes,
    List<ImportedSceneOutlineState>? sceneOutlineStates,
    int? invalidAnnotationCount,
    int? invalidSubSceneCount,
    int? invalidReviewEntryCount,
    int? invalidDialogueOverrideCount,
    int? unresolvedStructureCount,
    Set<String>? mergeDuplicateCharacters,
    Map<String, int?>? annotationPlacementSelections,
  }) => ExternalImportPlan(
    bookTitle: bookTitle ?? this.bookTitle,
    items: items ?? this.items,
    unreadableFiles: unreadableFiles ?? this.unreadableFiles,
    annotationScenes: annotationScenes ?? this.annotationScenes,
    workbenchScenes: workbenchScenes ?? this.workbenchScenes,
    sceneOutlineStates: sceneOutlineStates ?? this.sceneOutlineStates,
    invalidAnnotationCount:
        invalidAnnotationCount ?? this.invalidAnnotationCount,
    invalidSubSceneCount: invalidSubSceneCount ?? this.invalidSubSceneCount,
    invalidReviewEntryCount:
        invalidReviewEntryCount ?? this.invalidReviewEntryCount,
    invalidDialogueOverrideCount:
        invalidDialogueOverrideCount ?? this.invalidDialogueOverrideCount,
    unresolvedStructureCount:
        unresolvedStructureCount ?? this.unresolvedStructureCount,
    mergeDuplicateCharacters:
        mergeDuplicateCharacters ?? this.mergeDuplicateCharacters,
    annotationPlacementSelections:
        annotationPlacementSelections ?? this.annotationPlacementSelections,
  );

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
    this.skippedAnnotationCount = 0,
    this.authorSkippedAnnotationCount = 0,
    this.unmatchedAnnotationCount = 0,
    this.invalidAnnotationCount = 0,
    this.invalidSubSceneCount = 0,
    this.invalidReviewEntryCount = 0,
    this.invalidDialogueOverrideCount = 0,
    this.unresolvedStructureCount = 0,
    this.subSceneCount = 0,
    this.reviewEntryCount = 0,
    this.dialogueOverrideCount = 0,
  });

  final ProjectRecord project;
  final int chapterCount;
  final int characterCount;
  final int worldNodeCount;
  final int annotationCount;
  final int skippedAnnotationCount;
  final int authorSkippedAnnotationCount;
  final int unmatchedAnnotationCount;
  final int invalidAnnotationCount;
  final int invalidSubSceneCount;
  final int invalidReviewEntryCount;
  final int invalidDialogueOverrideCount;
  final int unresolvedStructureCount;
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

bool _isStructuralDirectoryName(String segment) {
  final normalized = segment.toLowerCase();
  return _manuscriptDirectoryNames.contains(normalized) ||
      _characterDirectoryNames.contains(normalized) ||
      _worldDirectoryNames.contains(normalized) ||
      _looksLikeVolumeDirectory(segment);
}

bool _isFileCompatibleWithStructuralDirectory(String segment, File file) {
  final name = file.uri.pathSegments.last;
  final stem = _stripExtension(name);
  final normalized = segment.toLowerCase();
  if (_looksLikeVolumeDirectory(segment)) return true;
  if (_characterDirectoryNames.contains(normalized)) {
    if (_characterNamePattern.hasMatch(stem)) return true;
    return !(_chapterFileStemPattern.hasMatch(stem) ||
        _chapterUnderscorePattern.hasMatch(stem) ||
        _numericPrefixPattern.hasMatch(stem) ||
        _outlineNamePattern.hasMatch(stem) ||
        _worldNamePattern.hasMatch(stem) ||
        _detailedOutlineNamePattern.hasMatch(stem));
  }
  if (_worldDirectoryNames.contains(normalized)) {
    if (_worldNamePattern.hasMatch(stem)) return true;
    return !(_chapterFileStemPattern.hasMatch(stem) ||
        _chapterUnderscorePattern.hasMatch(stem) ||
        _numericPrefixPattern.hasMatch(stem) ||
        _outlineNamePattern.hasMatch(stem) ||
        _characterNamePattern.hasMatch(stem) ||
        _detailedOutlineNamePattern.hasMatch(stem));
  }
  if (_manuscriptDirectoryNames.contains(normalized)) {
    return !(_outlineNamePattern.hasMatch(stem) ||
        _characterNamePattern.hasMatch(stem) ||
        _worldNamePattern.hasMatch(stem) ||
        _detailedOutlineNamePattern.hasMatch(stem));
  }
  return false;
}

List<String> _trimStructuralRootParts(List<String> parts, List<File> files) {
  var end = parts.length;
  while (end > 0) {
    final segment = parts[end - 1];
    if (!_isStructuralDirectoryName(segment)) break;
    if (!files.every(
      (file) => _isFileCompatibleWithStructuralDirectory(segment, file),
    )) {
      break;
    }
    end--;
  }
  return parts.sublist(0, end);
}

bool _selectedDirectoryCarriesStructuralName(Directory dir) {
  final parts = _pathParts(dir.absolute.path);
  if (parts.isEmpty) return false;
  final segment = parts.last;
  if (!_isStructuralDirectoryName(segment)) return false;
  if (_looksLikeVolumeDirectory(segment)) return true;
  for (final entity in dir.listSync(followLinks: false)) {
    if (entity is File &&
        !_isFileCompatibleWithStructuralDirectory(segment, entity)) {
      return false;
    }
    if (entity is Directory) {
      final child = _pathParts(entity.absolute.path).last;
      if (_isStructuralDirectoryName(child) && child != segment) {
        return false;
      }
    }
  }
  return true;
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

String _normalizedVolumeTitle(String segment) {
  var title = segment.trim().replaceFirst(
    RegExp(r'^(?:正文|章节|chapters?|manuscript)[ \t　_.\-]+', caseSensitive: false),
    '',
  );
  title = title.replaceAll('_', ' ').replaceAll(RegExp(r'[ \t　]+'), ' ').trim();
  return title;
}

bool _looksLikeVolumeDirectory(String segment) {
  final normalized = _normalizedVolumeTitle(segment);
  if (normalized.isEmpty) return false;
  if (RegExp(
    r'^第[ \t　]*[零〇○一二两三四五六七八九十百千万0-9]+[ \t　]*卷',
  ).hasMatch(normalized)) {
    return true;
  }
  return RegExp(
    r'^(?:卷|vol\.?|volume)[ \t　_.\-]*[0-9IVXLCDM零〇○一二两三四五六七八九十百千万]+',
    caseSensitive: false,
  ).hasMatch(normalized);
}

String? _volumeTitleFromRelativePath(String relativePath) {
  final parts = _pathParts(relativePath);
  if (parts.length < 2) return null;
  final directories = parts.sublist(0, parts.length - 1);
  final manuscriptIndex = directories.lastIndexWhere(
    (segment) => segment == '正文',
  );
  if (manuscriptIndex >= 0 && manuscriptIndex + 1 < directories.length) {
    for (var i = directories.length - 1; i > manuscriptIndex; i--) {
      if (_looksLikeVolumeDirectory(directories[i])) {
        final volume = _normalizedVolumeTitle(directories[i]);
        return volume.isEmpty ? null : volume;
      }
    }
    final volume = _normalizedVolumeTitle(directories[manuscriptIndex + 1]);
    return volume.isEmpty ? null : volume;
  }
  for (var i = directories.length - 1; i >= 0; i--) {
    final segment = directories[i];
    if (_looksLikeVolumeDirectory(segment)) {
      final volume = _normalizedVolumeTitle(segment);
      return volume.isEmpty ? null : volume;
    }
  }
  return null;
}

bool _isManuscriptDirectorySegment(String segment) {
  final normalized = segment.trim();
  if (_manuscriptDirectoryNames.contains(normalized.toLowerCase())) {
    return true;
  }
  return RegExp(
    r'^(?:正文|章节|chapters?|manuscript)(?:[ \t　_.\-]|$)',
    caseSensitive: false,
  ).hasMatch(normalized);
}

ImportedDocumentRole? _inferRoleFromDirectory(String fullPath) {
  for (final segment in _directorySegments(fullPath).reversed) {
    final normalized = segment.toLowerCase();
    if (_isManuscriptDirectorySegment(segment)) {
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
  final frontmatterName = frontmatter['name']?.trim() ?? '';
  final hasName = frontmatterName.isNotEmpty;
  final hasCharacterName =
      hasName && !_isCharacterDirectoryGuideName(frontmatterName);
  return switch (role) {
    ImportedDocumentRole.characterSetting =>
      hasCharacterName ||
          (_isInCharacterDirectory(fullPath) &&
              !_isCharacterDirectoryGuideName(_filenameStemFromPath(fullPath))),
    ImportedDocumentRole.worldSetting => hasName,
    _ => false,
  };
}

String _filenameStemFromPath(String fullPath) {
  return _stripExtension(_pathParts(fullPath).last);
}

bool _isCharacterDirectoryGuideName(String raw) {
  final name = _cleanInlineMarkdown(raw).trim();
  if (name.isEmpty) return true;
  if (_isGenericCharacterSectionHeading(name)) return true;
  if (_genericDocumentHeading.hasMatch(name)) return true;
  if (_looksLikeNoteLabel(name)) return true;
  if (RegExp(
    r'^(?:readme|index|notes?|guide|template|example|overview|changelog|license|about)(?:[ ._-].*)?$',
    caseSensitive: false,
  ).hasMatch(name)) {
    return true;
  }
  if (RegExp(
    r'^(?:主要人物|重要人物|次要人物|主角|配角|群像|人物列表|人物清单|人物总览|人物简介|人物介绍|人物说明|人物关系|人物关系说明|人物关系图|角色说明|角色介绍|角色列表|角色总览|世界观|设定总览|设定说明)$',
  ).hasMatch(name)) {
    return true;
  }
  return RegExp(
    r'^(?:人物|角色|世界|设定|资料|全书|作品|关系|阵营|势力|分组).*(?:说明|须知|目录|索引|模板|示例|样例|总览|一览|介绍|概述|简介|更新记录|关系|列表|清单|档案|关系图)$',
  ).hasMatch(name);
}

final _outlineContentHint = RegExp(r'(全书总纲|故事总纲|作品总纲|总纲|分卷大纲|作品大纲|全书大纲|故事大纲)');
final _detailedOutlineContentHint = RegExp(r'(分场细纲|章节细纲|细纲)');
final _characterContentHint = RegExp(r'(人物志|人物档案|人物设定|角色设定|人物表)');
final _worldContentHint = RegExp(r'(世界观|设定资料|设定集|世界设定)');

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
    if (_worldContentHint.hasMatch(normalized)) {
      return ImportedDocumentRole.worldSetting;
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
    String? relativeRootPath;
    if (collected.tempDirectories.length == 1) {
      final extractedRoot = collected.tempDirectories.single;
      final topDirs = extractedRoot
          .listSync(followLinks: false)
          .whereType<Directory>()
          .where((d) => !d.path.split('/').last.startsWith('__MACOSX'))
          .where((d) => !d.path.split('/').last.startsWith('.'))
          .toList();
      relativeRootPath = topDirs.length == 1
          ? topDirs.single.absolute.path
          : extractedRoot.absolute.path;
    } else if (rawPaths.length == 1) {
      final single = rawPaths.single.trim();
      if (single.isNotEmpty &&
          FileSystemEntity.typeSync(single) == FileSystemEntityType.directory) {
        final directory = Directory(single).absolute;
        relativeRootPath =
            _selectedDirectoryCarriesStructuralName(directory) &&
                directory.parent.path != directory.path
            ? directory.parent.path
            : directory.path;
      }
    }
    return await prepareExternalImportFromFiles(
      collected.files,
      suggestedTitle: resolvedSuggested,
      unreadableFiles: [...collected.unreadableFiles, ...payload.errors],
      annotationScenes: payload.annotationScenes,
      workbenchScenes: payload.workbenchScenes,
      sceneOutlineStates: payload.sceneOutlineStates,
      invalidAnnotationCount: payload.invalidAnnotationCount,
      invalidSubSceneCount: payload.invalidSubSceneCount,
      invalidReviewEntryCount: payload.invalidReviewEntryCount,
      invalidDialogueOverrideCount: payload.invalidDialogueOverrideCount,
      unresolvedStructureCount: payload.unresolvedStructureCount,
      fileStructures: payload.fileStructures,
      relativeRootPath: relativeRootPath,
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
  List<ImportedSceneOutlineState> sceneOutlineStates,
  int invalidAnnotationCount,
  int invalidSubSceneCount,
  int invalidReviewEntryCount,
  int invalidDialogueOverrideCount,
  int unresolvedStructureCount,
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
      if (entity is! File) continue;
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
  final sceneOutlineStates = <ImportedSceneOutlineState>[];
  var invalidAnnotationCount = 0;
  var invalidSubSceneCount = 0;
  var invalidReviewEntryCount = 0;
  var invalidDialogueOverrideCount = 0;
  var unresolvedStructureCount = 0;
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
        var hasUnrecognizedScene = false;
        for (final rawScene in rawScenes) {
          try {
            workbenchScenes.add(ImportedSceneWorkbenchData.fromJson(rawScene));
          } on FormatException {
            final lost = _lostWorkbenchCounts(rawScene);
            if (!lost.recognized) {
              hasUnrecognizedScene = true;
            }
            invalidSubSceneCount += lost.subScenes;
            invalidReviewEntryCount += lost.reviews;
            invalidDialogueOverrideCount += lost.dialogueOverrides;
          }
        }
        if (hasUnrecognizedScene) {
          errors.add(file.path);
        }
      } else {
        for (final rawScene in rawScenes) {
          try {
            final parsed = ImportedSceneAnnotations.parseLenient(rawScene);
            annotationScenes.add(parsed.scene);
            invalidAnnotationCount += parsed.invalidAnnotationCount;
          } on FormatException {
            invalidAnnotationCount += _lostAnnotationCount(rawScene);
          }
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
      unresolvedStructureCount += _readImportedFileStructures(
        file,
        fileStructures,
        sceneOutlineStates,
      );
    } on FormatException {
      unresolvedStructureCount += 1;
    } on FileSystemException {
      unresolvedStructureCount += 1;
    }
  }
  return (
    annotationScenes: annotationScenes,
    workbenchScenes: workbenchScenes,
    sceneOutlineStates: sceneOutlineStates,
    invalidAnnotationCount: invalidAnnotationCount,
    invalidSubSceneCount: invalidSubSceneCount,
    invalidReviewEntryCount: invalidReviewEntryCount,
    invalidDialogueOverrideCount: invalidDialogueOverrideCount,
    unresolvedStructureCount: unresolvedStructureCount,
    fileStructures: fileStructures,
    errors: errors,
  );
}

int _lostAnnotationCount(Object? rawScene) {
  if (rawScene is Map) {
    final annotations = rawScene['annotations'];
    if (annotations is List) return annotations.length;
  }
  return 1;
}

({bool recognized, int subScenes, int reviews, int dialogueOverrides})
_lostWorkbenchCounts(Object? rawScene) {
  if (rawScene is! Map) {
    return (recognized: false, subScenes: 0, reviews: 0, dialogueOverrides: 0);
  }
  final rawSubScenes = rawScene['subScenes'];
  final rawOverrides = rawScene['dialogueOverrides'];
  var recognized = true;
  var reviews = 0;
  final subScenes = rawSubScenes is List ? rawSubScenes : const <Object?>[];
  if (rawSubScenes is! List) {
    recognized = false;
  }
  for (final rawSubScene in subScenes) {
    if (rawSubScene is! Map || rawSubScene['reviews'] is! List) {
      recognized = false;
      continue;
    }
    reviews += (rawSubScene['reviews'] as List).length;
  }
  final dialogueOverrides = rawOverrides is List ? rawOverrides.length : 0;
  if (rawOverrides is! List) {
    recognized = false;
  }
  return (
    recognized: recognized,
    subScenes: subScenes.length,
    reviews: reviews,
    dialogueOverrides: dialogueOverrides,
  );
}

int _readImportedFileStructures(
  File manifestFile,
  Map<String, ImportedDocumentStructure> target,
  List<ImportedSceneOutlineState> targetSceneStates,
) {
  final decoded = jsonDecode(manifestFile.readAsStringSync());
  if (decoded is! Map || decoded['schemaVersion'] != 1) {
    throw const FormatException('作品结构文件版本不支持');
  }
  final manifestDirectory = manifestFile.parent.absolute;
  final directoryPrefix =
      manifestDirectory.path.endsWith(Platform.pathSeparator)
      ? manifestDirectory.path
      : '${manifestDirectory.path}${Platform.pathSeparator}';
  final parsedEntries = <String, ImportedDocumentStructure>{};
  var unresolvedCount = 0;
  final rawFiles = decoded['files'];
  if (rawFiles is List) {
    for (final rawFile in rawFiles) {
      if (rawFile is! Map) {
        unresolvedCount += 1;
        continue;
      }
      final path = rawFile['path'];
      final roleName = rawFile['role'];
      final entryLevel = rawFile['entryLevel'];
      final rawOrder = rawFile['order'];
      final rawVolume = rawFile['volume'];
      final rawChapterLabel = rawFile['chapterLabel'];
      final rawTitle = rawFile['title'];
      if (path is! String ||
          path.trim().isEmpty ||
          roleName is! String ||
          entryLevel is! int ||
          entryLevel < 1 ||
          entryLevel > 6 ||
          (rawVolume != null && rawVolume is! String) ||
          (rawChapterLabel != null && rawChapterLabel is! String) ||
          (rawTitle != null && rawTitle is! String)) {
        unresolvedCount += 1;
        continue;
      }
      final role = switch (roleName) {
        'manuscript' => ImportedDocumentRole.manuscript,
        'characterSetting' => ImportedDocumentRole.characterSetting,
        'worldSetting' => ImportedDocumentRole.worldSetting,
        'detailedOutline' => ImportedDocumentRole.detailedOutline,
        _ => null,
      };
      if (role == null) {
        unresolvedCount += 1;
        continue;
      }
      if (rawOrder != null && (rawOrder is! int || rawOrder < 1)) {
        unresolvedCount += 1;
        continue;
      }
      final chapterOrder = rawOrder as int?;
      if (role == ImportedDocumentRole.manuscript &&
          (chapterOrder == null ||
              rawVolume is! String ||
              rawChapterLabel is! String ||
              rawTitle is! String)) {
        unresolvedCount += 1;
        continue;
      }
      final String resolvedPath;
      try {
        resolvedPath = File.fromUri(
          manifestDirectory.uri.resolve(path),
        ).absolute.path;
      } on FormatException {
        unresolvedCount += 1;
        continue;
      }
      if (!resolvedPath.startsWith(directoryPrefix)) {
        unresolvedCount += 1;
        continue;
      }
      parsedEntries[resolvedPath] = ImportedDocumentStructure(
        role: role,
        entryLevel: entryLevel,
        path: path.trim(),
        chapterOrder: chapterOrder,
        volumeTitle: rawVolume is String ? rawVolume.trim() : '',
        chapterLabel: rawChapterLabel is String ? rawChapterLabel.trim() : '',
        title: rawTitle is String ? rawTitle.trim() : '',
      );
    }
  } else {
    unresolvedCount += 1;
  }
  final rawSceneStates = decoded['sceneStates'];
  final parsedSceneStates = <ImportedSceneOutlineState>[];
  if (rawSceneStates is List) {
    for (final rawState in rawSceneStates) {
      try {
        parsedSceneStates.add(ImportedSceneOutlineState.fromJson(rawState));
      } on FormatException {
        unresolvedCount += 1;
      }
    }
  } else {
    unresolvedCount += 1;
  }
  target.addAll(parsedEntries);
  targetSceneStates.addAll(parsedSceneStates);
  return unresolvedCount;
}

Future<ExternalImportPlan> prepareExternalImportFromFiles(
  List<File> files, {
  String? suggestedTitle,
  List<String> unreadableFiles = const [],
  List<ImportedSceneAnnotations> annotationScenes = const [],
  List<ImportedSceneWorkbenchData> workbenchScenes = const [],
  List<ImportedSceneOutlineState> sceneOutlineStates = const [],
  int invalidAnnotationCount = 0,
  int invalidSubSceneCount = 0,
  int invalidReviewEntryCount = 0,
  int invalidDialogueOverrideCount = 0,
  int unresolvedStructureCount = 0,
  Map<String, ImportedDocumentStructure> fileStructures = const {},
  String? relativeRootPath,
  ImportExportProgressCallback? onProgress,
}) async {
  final items = <ImportedDocumentItem>[];
  await reportImportExportProgress(
    onProgress,
    files.isEmpty ? '正在整理导入预览…' : '正在识别导入文件（共 ${files.length} 个）…',
    fraction: files.isEmpty ? null : 0,
  );
  final reportEvery = files.length <= 50 ? 1 : (files.length / 50).ceil();
  final importRootParts = relativeRootPath != null
      ? _pathParts(relativeRootPath)
      : files.length > 1
      ? _trimStructuralRootParts(_commonDirectoryParts(files), files)
      : const <String>[];
  for (var i = 0; i < files.length; i++) {
    final file = files[i];
    final relativePath = _relativeImportPath(file, importRootParts);
    final relativeVolume = _volumeTitleFromRelativePath(relativePath);
    final rawContent = file.readAsStringSync();
    final name = file.uri.pathSegments.isEmpty
        ? file.path
        : file.uri.pathSegments.last;
    final declaredStructure = fileStructures[file.absolute.path];
    final isDeclaredManuscript =
        declaredStructure != null &&
        declaredStructure.role == ImportedDocumentRole.manuscript;
    final exportedHeading = isDeclaredManuscript
        ? _exportedChapterHeading.firstMatch(rawContent)
        : null;
    final declaredSourcePath = declaredStructure != null
        ? declaredStructure.path
        : relativePath;
    if (isDeclaredManuscript) {
      final chapterVolume = declaredStructure.volumeTitle;
      items.add(
        ImportedDocumentItem(
          sourceName: name,
          content: rawContent,
          role: ImportedDocumentRole.manuscript,
          exportedChapter: ParsedChapter(
            title: declaredStructure.title,
            body: exportedHeading == null
                ? rawContent
                : rawContent.substring(exportedHeading.end),
            volumeTitle: chapterVolume,
            chapterLabel: declaredStructure.chapterLabel,
            sourcePath: declaredSourcePath,
          ),
          declaredChapterOrder: declaredStructure.chapterOrder,
          volumeTitle: chapterVolume,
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
            final volume = relativeVolume ?? '';
            items.addAll([
              for (final item in split)
                if (item.role == ImportedDocumentRole.manuscript &&
                    volume.isNotEmpty)
                  item.copyWith(volumeTitle: volume)
                else
                  item,
            ]);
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
                volumeTitle: role == ImportedDocumentRole.manuscript
                    ? (relativeVolume ?? '')
                    : '',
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
    sceneOutlineStates: sceneOutlineStates,
    invalidAnnotationCount: invalidAnnotationCount,
    invalidSubSceneCount: invalidSubSceneCount,
    invalidReviewEntryCount: invalidReviewEntryCount,
    invalidDialogueOverrideCount: invalidDialogueOverrideCount,
    unresolvedStructureCount: unresolvedStructureCount,
  );
}

final _chapterHeadingLine = RegExp(
  r'^[ \t\u3000]*(?:#{1,3}[ \t]+)?(第[ \t\u3000]*[一二三四五六七八九十百千万零〇○两0-9]+[ \t\u3000]*[章回节卷](?:(?:[ \t\u3000]+|[:：·—\-_]+)[^\n。]{0,80})?|Chapter[ \t]+(?:\d+|[IVXLCDM]+)(?=[ \t:.\-\]]|$)(?:[ \t:.\-]+[^\n]{0,80})?)[ \t\u3000]*$',
  multiLine: true,
  caseSensitive: false,
);
final _specialSectionHeadingLine = RegExp(
  r'^[ \t　]*#{1,3}[ \t　]+('
  r'序章|序言|序幕|楔子|引子|尾声|终章|后记|番外|外传|附录|'
  r'Prologue|Epilogue|Afterword|Appendix|Side\s+Story'
  r')(?:(?:[ \t　]+|[:：·—\-_]+)[^\n]{0,80})?[ \t　]*$',
  multiLine: true,
  caseSensitive: false,
);

bool _isVolumeHeadingTitle(String title) {
  final parsed = _parseChapterHeading(title);
  return parsed != null && parsed.$2 == '卷';
}

String _chapterHeadingIdentity(String title) {
  final parsed = _parseChapterHeading(title);
  if (parsed != null) return '${parsed.$2}:${parsed.$1}';
  return 'title:${title.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase()}';
}

bool _looksLikeTocLabelLine(String line) {
  final normalized = line
      .replaceFirst(RegExp(r'^#{1,6}[ \t　]*'), '')
      .replaceAll(RegExp(r'[\s　:：·\-—_*]'), '')
      .toLowerCase();
  return RegExp(
    r'^(目录|目次|总目录|章节目录|contents|tableofcontents|chapterlist)$',
  ).hasMatch(normalized);
}

bool _looksLikeTocEntryBody(String body) {
  final trimmed = body.trim();
  if (trimmed.isEmpty) return true;
  final lines = trimmed.split('\n');
  return lines.every((line) {
    final trimmedLine = line.trim();
    return trimmedLine.isEmpty ||
        RegExp(r'^[\d.．·…\-—_*•]+$').hasMatch(trimmedLine);
  });
}

int _markdownHeadingLevel(String raw) {
  final match = RegExp(r'^[ \t　]*(#{1,3})[ \t]').firstMatch(raw);
  return match == null ? 0 : match.group(1)!.length;
}

({List<ParsedChapter> chapters, ManuscriptTocInfo tocInfo})
splitManuscriptChaptersDetailed(
  String content, {
  required String fallbackTitle,
  bool keepSkippedTocChapters = false,
  bool skipAmbiguousLeadingTocChapters = false,
}) {
  const emptyInfo = ManuscriptTocInfo.empty;
  final normalized = content
      .replaceAll('\r\n', '\n')
      .replaceAll(_blankBoundaryLines, '');
  if (normalized.trim().isEmpty) {
    return (chapters: const <ParsedChapter>[], tocInfo: emptyInfo);
  }
  final candidates =
      <({int start, int end, String title, int order, int level})>[];
  for (final match in _chapterHeadingLine.allMatches(normalized)) {
    candidates.add((
      start: match.start,
      end: match.end,
      title: match.group(1)!.trim(),
      order: candidates.length,
      level: _markdownHeadingLevel(match.group(0)!),
    ));
  }
  final chapterMarkdownLevels = <int>{
    for (final candidate in candidates)
      if (!_isVolumeHeadingTitle(candidate.title) && candidate.level > 0)
        candidate.level,
  };
  final rawSpecialCandidates =
      <({int start, int end, String title, int order, int level})>[];
  for (final match in _specialSectionHeadingLine.allMatches(normalized)) {
    if (candidates.any(
      (candidate) => match.start < candidate.end && candidate.start < match.end,
    )) {
      continue;
    }
    final rawHeading = match.group(0)!;
    final title = rawHeading
        .replaceFirst(RegExp(r'^[ \t　]*#{1,3}[ \t　]+'), '')
        .trim();
    rawSpecialCandidates.add((
      start: match.start,
      end: match.end,
      title: title,
      order: 0,
      level: _markdownHeadingLevel(rawHeading),
    ));
  }
  int? shallowestSpecialLevel;
  for (final special in rawSpecialCandidates) {
    if (shallowestSpecialLevel == null ||
        special.level < shallowestSpecialLevel) {
      shallowestSpecialLevel = special.level;
    }
  }
  for (final special in rawSpecialCandidates) {
    final accepted = chapterMarkdownLevels.isNotEmpty
        ? chapterMarkdownLevels.contains(special.level)
        : special.level == shallowestSpecialLevel;
    if (!accepted) continue;
    candidates.add((
      start: special.start,
      end: special.end,
      title: special.title,
      order: candidates.length,
      level: special.level,
    ));
  }
  candidates.sort(
    (left, right) => left.start != right.start
        ? left.start.compareTo(right.start)
        : left.order.compareTo(right.order),
  );
  if (candidates.isEmpty) {
    final h1Match = RegExp(
      r'^#[ \t]+([^\n]+)(?:\n([\s\S]*))?$',
    ).firstMatch(normalized);
    if (h1Match != null) {
      return (
        chapters: [
          ParsedChapter(
            title: h1Match.group(1)!.trim(),
            body: (h1Match.group(2) ?? '').replaceAll(_blankBoundaryLines, ''),
          ),
        ],
        tocInfo: emptyInfo,
      );
    }
    return (
      chapters: [
        ParsedChapter(
          title: fallbackTitle
              .replaceFirst(_numericPrefixPattern, '')
              .replaceFirstMapped(
                _chapterUnderscorePattern,
                (m) => '${m.group(1)} ',
              ),
          body: normalized,
        ),
      ],
      tocInfo: emptyInfo,
    );
  }

  final events =
      <({int start, int end, String title, bool isVolume, String body})>[];
  for (var i = 0; i < candidates.length; i++) {
    final candidate = candidates[i];
    final bodyEnd = i + 1 < candidates.length
        ? candidates[i + 1].start
        : normalized.length;
    events.add((
      start: candidate.start,
      end: candidate.end,
      title: candidate.title,
      isVolume: _isVolumeHeadingTitle(candidate.title),
      body: normalized
          .substring(candidate.end, bodyEnd)
          .replaceAll(_blankBoundaryLines, ''),
    ));
  }

  final leadingEmptyIndexes = <int>[];
  for (var i = 0; i < events.length; i++) {
    if (events[i].isVolume) break;
    if (!_looksLikeTocEntryBody(events[i].body)) break;
    leadingEmptyIndexes.add(i);
  }
  final matchedTocIndexes = <int>{};
  if (leadingEmptyIndexes.isNotEmpty) {
    final volumes = <String>[];
    var currentVolume = '';
    for (final event in events) {
      if (event.isVolume) currentVolume = event.title;
      volumes.add(currentVolume);
    }
    var searchStart = leadingEmptyIndexes.last + 1;
    for (final candidateIndex in leadingEmptyIndexes) {
      final identity = _chapterHeadingIdentity(events[candidateIndex].title);
      for (var j = searchStart; j < events.length; j++) {
        if (events[j].isVolume) continue;
        if (_chapterHeadingIdentity(events[j].title) != identity) continue;
        if (volumes[j] != volumes[candidateIndex]) continue;
        matchedTocIndexes.add(candidateIndex);
        searchStart = j + 1;
        break;
      }
    }
  }
  final skippedTocTitles = <String>[
    for (final index in leadingEmptyIndexes)
      if (matchedTocIndexes.contains(index)) events[index].title,
  ];
  final ambiguousLeadingTitles = <String>[
    for (final index in leadingEmptyIndexes)
      if (!matchedTocIndexes.contains(index)) events[index].title,
  ];
  final tocInfo = ManuscriptTocInfo(
    skippedTocTitles: skippedTocTitles,
    ambiguousLeadingTitles: ambiguousLeadingTitles,
  );
  final effectiveSkippedIndexes = <int>{
    if (!keepSkippedTocChapters) ...matchedTocIndexes,
    if (skipAmbiguousLeadingTocChapters)
      for (final index in leadingEmptyIndexes)
        if (!matchedTocIndexes.contains(index)) index,
  };

  final keptEventIndexes = <int>[
    for (var i = 0; i < events.length; i++)
      if (!effectiveSkippedIndexes.contains(i)) i,
  ];
  if (keptEventIndexes.isEmpty) {
    return (chapters: const <ParsedChapter>[], tocInfo: tocInfo);
  }
  final firstKeptStart = events[keptEventIndexes.first].start;
  String prefix;
  if (leadingEmptyIndexes.isEmpty) {
    prefix = normalized
        .substring(0, firstKeptStart)
        .replaceAll(_blankBoundaryLines, '');
  } else {
    final buffer = StringBuffer();
    var cursor = 0;
    final sortedSkipped = effectiveSkippedIndexes.toList()..sort();
    for (final index in sortedSkipped) {
      final event = events[index];
      if (event.start >= firstKeptStart) break;
      buffer.write(normalized.substring(cursor, event.start));
      cursor = event.end;
    }
    buffer.write(normalized.substring(cursor, firstKeptStart));
    final lines = buffer.toString().split('\n');
    final keptLines = <String>[
      for (final line in lines)
        if (!_looksLikeTocLabelLine(line.trim())) line,
    ];
    prefix = keptLines.join('\n').replaceAll(_blankBoundaryLines, '');
  }

  final chapters = <ParsedChapter>[];
  if (prefix.trim().isNotEmpty) {
    chapters.add(ParsedChapter(title: '序言', body: prefix));
  }
  var currentVolume = '';
  var pendingVolumeIntro = '';
  for (final index in keptEventIndexes) {
    final event = events[index];
    if (event.isVolume) {
      currentVolume = event.title;
      final intro = event.body.trim();
      if (intro.isNotEmpty) {
        pendingVolumeIntro = pendingVolumeIntro.isEmpty
            ? intro
            : '$pendingVolumeIntro\n\n$intro';
      }
      continue;
    }
    var body = event.body;
    if (pendingVolumeIntro.isNotEmpty) {
      body = body.isEmpty ? pendingVolumeIntro : '$pendingVolumeIntro\n\n$body';
      pendingVolumeIntro = '';
    }
    chapters.add(
      ParsedChapter(title: event.title, body: body, volumeTitle: currentVolume),
    );
  }
  if (pendingVolumeIntro.isNotEmpty) {
    if (chapters.isNotEmpty) {
      final last = chapters.removeLast();
      final joined = last.body.isEmpty
          ? pendingVolumeIntro
          : '${last.body}\n\n$pendingVolumeIntro';
      chapters.add(
        ParsedChapter(
          title: last.title,
          body: joined,
          volumeTitle: last.volumeTitle,
        ),
      );
    } else {
      chapters.add(
        ParsedChapter(
          title: currentVolume.isEmpty ? fallbackTitle : currentVolume,
          body: pendingVolumeIntro,
          volumeTitle: currentVolume,
        ),
      );
    }
  }
  return (chapters: chapters, tocInfo: tocInfo);
}

List<ParsedChapter> splitManuscriptChapters(
  String content, {
  required String fallbackTitle,
  bool keepSkippedTocChapters = false,
  bool skipAmbiguousLeadingTocChapters = false,
}) {
  return splitManuscriptChaptersDetailed(
    content,
    fallbackTitle: fallbackTitle,
    keepSkippedTocChapters: keepSkippedTocChapters,
    skipAmbiguousLeadingTocChapters: skipAmbiguousLeadingTocChapters,
  ).chapters;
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

class ParsedCharacterUnclassifiedRow {
  const ParsedCharacterUnclassifiedRow({
    required this.rowNumber,
    required this.summary,
    this.sectionHeading,
  });

  final int rowNumber;
  final String summary;
  final String? sectionHeading;
}

class ParsedCharacterDocument {
  const ParsedCharacterDocument({
    required this.entries,
    required this.supplements,
    this.unclassifiedRows = const [],
  });

  final List<ParsedCharacterEntry> entries;
  final List<ParsedCharacterSupplement> supplements;
  final List<ParsedCharacterUnclassifiedRow> unclassifiedRows;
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

class ParsedWorldUnclassifiedRow {
  const ParsedWorldUnclassifiedRow({
    required this.rowNumber,
    required this.summary,
    required this.entry,
    this.sectionHeading,
  });

  final int rowNumber;
  final String summary;
  final ParsedWorldEntry entry;
  final String? sectionHeading;
}

class ParsedWorldGroup {
  const ParsedWorldGroup({
    required this.title,
    required this.note,
    required this.lineIndex,
  });

  final String title;
  final String note;
  final int lineIndex;
}

class ParsedWorldDocument {
  const ParsedWorldDocument({
    required this.entries,
    this.unclassifiedRows = const [],
    this.groups = const [],
  });

  final List<ParsedWorldEntry> entries;
  final List<ParsedWorldUnclassifiedRow> unclassifiedRows;
  final List<ParsedWorldGroup> groups;
}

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
final _tableNoteLabelPattern = RegExp(
  r'^(?:使用说明|补充说明|备注说明|注释说明|注意事项|说明|备注|注释|注解|注|提示|注意|附注|补充|总结|小结|综述|须知)(?:[0-9]+)?(?:[ \t　:：（(].*)?$',
  caseSensitive: false,
);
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
  return cells.every(_tableSeparatorCell.hasMatch);
}

List<_MarkdownTable> _extractMarkdownTables(List<String> lines) {
  final tables = <_MarkdownTable>[];
  final headingStack = <_HeadingLine>[];
  var i = 0;
  while (i < lines.length) {
    final heading = _anyMarkdownHeading.firstMatch(lines[i].trim());
    if (heading != null) {
      final level = heading.group(1)!.length;
      while (headingStack.isNotEmpty && headingStack.last.level >= level) {
        headingStack.removeLast();
      }
      headingStack.add(
        _HeadingLine(
          level: level,
          title: _cleanInlineMarkdown(heading.group(2)!.trim()),
          lineIndex: i,
        ),
      );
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
      tables.add(
        _MarkdownTable(
          header: header,
          rows: rows,
          startLine: i,
          endLine: j,
          sectionHeading: _groupPathFromTitles([
            for (final heading in headingStack) heading.title,
          ]),
        ),
      );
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

bool _looksLikeProseHeading(String raw) {
  final title = _cleanInlineMarkdown(raw).trim();
  if (title.isEmpty) return false;
  if (RegExp(r'[（()）]').hasMatch(title)) return false;
  if (RegExp(r'^[A-Za-z0-9]').hasMatch(title)) return false;
  if (title.length < 8) return false;
  return RegExp(
    r'(有些|只肯|另一个人|别人|之间|彼此|互相|他们|她们|我们|你们|关于|那些|这些|因为|所以|为了|没有|不会|不能|愿意|喜欢|讨厌|欠|跟|对|向|给|把|被)',
  ).hasMatch(title);
}

bool _isRelationshipNotesHeading(String raw) {
  final title = _cleanInlineMarkdown(raw).trim();
  if (title.isEmpty) return false;
  final normalized = title.replaceAll(RegExp(r'[\s：:·\-—()（）]'), '');
  if (RegExp(r'(关系|羁绊)').hasMatch(normalized)) {
    return true;
  }
  return _looksLikeProseHeading(title);
}

bool _hasRelationshipNotesAncestor(
  List<_HeadingLine> headings,
  _HeadingLine heading,
) {
  final stack = <_HeadingLine>[];
  for (final candidate in headings) {
    if (candidate.lineIndex >= heading.lineIndex) break;
    while (stack.isNotEmpty && stack.last.level >= candidate.level) {
      stack.removeLast();
    }
    stack.add(candidate);
  }
  return stack.any((ancestor) => _isRelationshipNotesHeading(ancestor.title));
}

final _characterProfileLabelPattern = RegExp(
  r'^(?:身份|定位|角色|职位|头衔|阵营|职业|核心需求|需求|目标|动机|欲望|目的|备注|注释|简介|概述|概要|描述|性格|外貌|形象|设定|小传|背景|经历|role|need|goal|note|summary|description)$',
  caseSensitive: false,
);
final _characterProfileLinePattern = RegExp(
  r'^(?:[-*•]\s+)?(?:\*\*)?(?:身份|定位|角色|职位|头衔|阵营|职业|核心需求|需求|目标|动机|欲望|目的|备注|注释|简介|概述|概要|描述|性格|外貌|形象|设定|小传|背景|经历|role|need|goal|note|summary|description)(?:\*\*)?\s*[:：]',
  caseSensitive: false,
);

bool _headingHasCharacterProfile(
  List<_HeadingLine> headings,
  List<String> lines,
  _HeadingLine heading,
) {
  var endLine = lines.length;
  for (final candidate in headings) {
    if (candidate.lineIndex <= heading.lineIndex) continue;
    if (candidate.level <= heading.level) {
      endLine = candidate.lineIndex;
      break;
    }
  }
  for (var i = heading.lineIndex + 1; i < endLine; i++) {
    final trimmed = lines[i].trim();
    if (trimmed.isEmpty) continue;
    final headingMatch = _anyMarkdownHeading.firstMatch(trimmed);
    if (headingMatch != null) {
      final title = _cleanInlineMarkdown(headingMatch.group(2)!);
      if (_characterProfileLabelPattern.hasMatch(title)) return true;
      continue;
    }
    if (_characterProfileLinePattern.hasMatch(trimmed)) return true;
  }
  return false;
}

bool _isRelationshipNoteHeading(
  List<_HeadingLine> headings,
  List<String> lines,
  _HeadingLine heading,
) {
  if (_isRelationshipNotesHeading(heading.title)) return true;
  return _hasRelationshipNotesAncestor(headings, heading) &&
      !_headingHasCharacterProfile(headings, lines, heading);
}

bool _looksLikeCharacterName(String raw) {
  final name = _cleanInlineMarkdown(raw).trim();
  if (name.isEmpty) return false;
  if (_nameSectionKeywords.hasMatch(name)) return false;
  if (_looksLikeNoteLabel(name)) return false;
  if (_looksLikeWorldFieldHeading(name)) return false;
  if (_looksLikeProseHeading(name)) return false;
  if (RegExp(r'^第\s*[0-9一二三四五六七八九十百千万零〇两]+\s*[章节回卷部篇册集]').hasMatch(name)) {
    return false;
  }
  if (RegExp(r'[，,。！？!?；;]').hasMatch(name)) return false;
  if (RegExp(r'^[A-Za-z0-9]').hasMatch(name)) {
    return RegExp(r"^[A-Za-z0-9À-ɏͰ-ϿЀ-ӿ .'’()（）_\-]+$").hasMatch(name);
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

bool _looksLikeNoteLabel(String raw) {
  final text = _cleanInlineMarkdown(raw).trim();
  return text.isNotEmpty && _tableNoteLabelPattern.hasMatch(text);
}

bool _looksLikeCharacterTableName(String raw) {
  final name = _cleanInlineMarkdown(raw).trim();
  if (name.isEmpty) return false;
  if (_looksLikeCharacterName(name)) return true;
  final withoutAnnotations = name
      .replaceAll(RegExp(r'[（(][^（）()]*[）)]'), '')
      .trim();
  return withoutAnnotations.isNotEmpty &&
      withoutAnnotations != name &&
      _looksLikeCharacterName(withoutAnnotations);
}

bool _looksLikeWorldEntryTitle(String raw) {
  final title = _cleanInlineMarkdown(raw).trim();
  if (title.isEmpty) return false;
  if (_looksLikeWorldFieldHeading(title)) return false;
  if (_genericDocumentHeading.hasMatch(title)) return false;
  if (_looksLikeNoteLabel(title)) return false;
  if (RegExp(r'[。！？!?；;]').hasMatch(title)) return false;
  return true;
}

bool _looksLikeChapterEntryHeading(String raw) {
  final title = _cleanInlineMarkdown(raw).trim();
  if (title.isEmpty) return false;
  if (RegExp(r'^第[ \t　]*[0-9零〇○一二两三四五六七八九十百千万]+[ \t　]*[章回节]').hasMatch(title)) {
    return true;
  }
  if (RegExp(r'^(?:序章|楔子|引子|尾声|终章|后记|番外)(?:$|[ \t　：:·\-—])').hasMatch(title)) {
    return true;
  }
  return RegExp(
    r'^(?:chapter|ch\.?)[ \t]+(?:\d+|[IVXLCDM]+)\b',
    caseSensitive: false,
  ).hasMatch(title);
}

bool _looksLikeOutlineGroupHeading(String raw) {
  final title = _cleanInlineMarkdown(raw).trim();
  if (title.isEmpty) return false;
  if (_looksLikeChapterEntryHeading(title)) return false;
  if (RegExp(
    r'^第[ \t　]*[0-9零〇○一二两三四五六七八九十百千万]+[ \t　]*(?:册|部|篇|卷|集)(?:$|[ \t　：:·\-—])',
  ).hasMatch(title)) {
    return true;
  }
  return RegExp(
    r'^(?:book|volume|vol\.?)[ \t]*(?:\d+|[IVXLCDM]+|[零〇一二两三四五六七八九十百千万]+)(?:$|[ \t　：:·\-—])',
    caseSensitive: false,
  ).hasMatch(title);
}

Set<_HeadingLine>? _detailedOutlineChapterHeadings(
  List<_HeadingLine> headings,
) {
  final chapterHeadings = headings
      .where(
        (heading) =>
            !_genericDocumentHeading.hasMatch(heading.title.trim()) &&
            _looksLikeChapterEntryHeading(heading.title),
      )
      .toList();
  if (chapterHeadings.isEmpty) return null;
  return chapterHeadings.toSet();
}

int? _inferWorldEntryLevel(
  List<_HeadingLine> headings, {
  required bool detailedOutline,
}) {
  for (var level = 6; level >= 2; level--) {
    final candidates = headings
        .where(
          (heading) =>
              heading.level == level &&
              !_genericDocumentHeading.hasMatch(heading.title.trim()),
        )
        .toList();
    if (candidates.isEmpty) continue;
    final chapterLike = candidates
        .where((heading) => _looksLikeChapterEntryHeading(heading.title))
        .length;
    if (chapterLike * 2 > candidates.length) return level;
  }
  if (detailedOutline) {
    var deepestGroupLevel = 0;
    for (var level = 2; level <= 6; level++) {
      final candidates = headings
          .where(
            (heading) =>
                heading.level == level &&
                !_genericDocumentHeading.hasMatch(heading.title.trim()),
          )
          .toList();
      if (candidates.isEmpty) continue;
      final groupLike = candidates
          .where((heading) => _looksLikeOutlineGroupHeading(heading.title))
          .length;
      if (groupLike * 2 > candidates.length) deepestGroupLevel = level;
    }
    if (deepestGroupLevel > 0) {
      for (var level = 6; level > deepestGroupLevel; level--) {
        final candidates = headings
            .where(
              (heading) =>
                  heading.level == level &&
                  !_genericDocumentHeading.hasMatch(heading.title.trim()) &&
                  !_looksLikeWorldFieldHeading(heading.title) &&
                  !_looksLikeOutlineGroupHeading(heading.title),
            )
            .toList();
        if (candidates.isNotEmpty) return level;
      }
    }
  }
  final h2 = headings
      .where(
        (heading) =>
            heading.level == 2 &&
            !_genericDocumentHeading.hasMatch(heading.title.trim()),
      )
      .toList();
  final h3 = headings.where((heading) => heading.level == 3).toList();
  if (h2.isEmpty && h3.isEmpty) return null;
  if (h2.isEmpty) return 3;
  if (h3.isEmpty) return 2;
  final fieldLikeCount = h3
      .where((heading) => _looksLikeWorldFieldHeading(heading.title))
      .length;
  return fieldLikeCount * 2 > h3.length ? 2 : 3;
}

bool _isGenericCharacterSectionHeading(String heading) {
  final normalized = heading.replaceAll(RegExp(r'[\s：:·\-—()（）]'), '');
  return RegExp(
    r'^(人物|角色|人物表|人物档案|人物志|人物设定|角色设定|人物介绍|人物关系|人物关系表|人物一览|角色一览|人物列表|人物清单|cast|characters?)$',
    caseSensitive: false,
  ).hasMatch(normalized);
}

String? _groupPathFromTitles(Iterable<String> titles) {
  final kept = <String>[];
  for (final rawTitle in titles) {
    final title = rawTitle.trim();
    if (title.isEmpty) continue;
    if (_genericDocumentHeading.hasMatch(title)) continue;
    if (_looksLikeNoteLabel(title)) continue;
    if (_isGenericCharacterSectionHeading(title)) continue;
    if (kept.isNotEmpty && kept.last == title) continue;
    kept.add(title);
  }
  return kept.isEmpty ? null : kept.join(' / ');
}

String? _headingGroupPathForLine(
  List<_HeadingLine> headings,
  int lineIndex, {
  required int entryLevel,
}) {
  final stack = <_HeadingLine>[];
  for (final heading in headings) {
    if (heading.lineIndex >= lineIndex) break;
    if (heading.level >= entryLevel) continue;
    while (stack.isNotEmpty && stack.last.level >= heading.level) {
      stack.removeLast();
    }
    stack.add(heading);
  }
  return _groupPathFromTitles([for (final heading in stack) heading.title]);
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
    if (existing == null) {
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
          final parentExportedLevel = rawSectionExportLevel!;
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
        final fieldLevel = currentFieldLevel!;
        if (level > fieldLevel) {
          sectionLines[currentFieldKey]!.add(
            nestedHeadingLine(rawTitle, 4 + (level - fieldLevel)),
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
    '摘要' => 'summary',
    '引用摘要' => 'referenceSummary',
    '分类' || '类型' => 'type',
    '地点' || '位置' => 'location',
    '详情' || '附属信息' => 'detail',
    '规则摘要' || '规则' => 'ruleSummary',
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
  if (!_looksLikeCharacterTableName(name)) return null;
  final summaryParts = <String>[];
  final extraLines = <String>[];
  var role = '';
  var need = '';
  var note = '';
  var referenceSummary = '';

  void appendValue(String key, String value) {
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

  final columnCount = header.length > row.length ? header.length : row.length;
  for (var i = 0; i < columnCount; i++) {
    if (i == nameColumn) continue;
    final label = i < header.length ? header[i].trim() : '';
    final value = _cellAt(row, i);
    if (value.isEmpty || _tablePlaceholderValue.hasMatch(value)) continue;
    if (i >= header.length || label.isEmpty) {
      extraLines.add('- $value');
      continue;
    }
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

bool _isBlankTableKey(List<String> row, int keyColumn) {
  final raw = _cellAt(row, keyColumn);
  if (raw.isEmpty || _tablePlaceholderValue.hasMatch(raw)) return true;
  return _cleanInlineMarkdown(raw).trim().isEmpty;
}

bool _isNoteOnlyTableRow(List<String> header, List<String> row, int keyColumn) {
  var hasNoteValue = false;
  final columnCount = header.length > row.length ? header.length : row.length;
  for (var i = 0; i < columnCount; i++) {
    if (i == keyColumn) continue;
    final value = _cellAt(row, i);
    if (value.isEmpty || _tablePlaceholderValue.hasMatch(value)) continue;
    final label = i < header.length ? header[i].trim() : '';
    final normalized = label.replaceAll(RegExp(r'[\s*`：:]'), '').toLowerCase();
    if (RegExp(
      r'^(备注|注释|说明|注|note|notes|remark|remarks|comment|comments)$',
    ).hasMatch(normalized)) {
      hasNoteValue = true;
      continue;
    }
    return false;
  }
  return hasNoteValue;
}

String _prependSummaryGroup(String summary, String? group) {
  if (group == null) return summary.trim();
  final line = '- 分组：${group.trim()}';
  final body = summary.trim();
  return body.isEmpty ? line : '$line\n$body';
}

String? _formatTableFallbackRow({
  required List<String> header,
  required List<String> row,
  required int keyColumn,
}) {
  final lines = <String>[];
  final columnCount = header.length > row.length ? header.length : row.length;
  for (var i = 0; i < columnCount; i++) {
    if (i == keyColumn) continue;
    final value = _cellAt(row, i);
    if (value.isEmpty || _tablePlaceholderValue.hasMatch(value)) continue;
    final label = i < header.length ? header[i].trim() : '';
    lines.add(label.isEmpty ? '- $value' : '- $label：$value');
  }
  final keyValue = _cellAt(row, keyColumn);
  if (keyValue.isNotEmpty && !_tablePlaceholderValue.hasMatch(keyValue)) {
    final cleanedKey = _cleanInlineMarkdown(keyValue);
    if (cleanedKey.isNotEmpty) lines.insert(0, '- $cleanedKey');
  }
  return lines.isEmpty ? null : lines.join('\n');
}

ParsedCharacterEntry _appendCharacterSummary(
  ParsedCharacterEntry entry,
  String addition,
) {
  final extra = addition.trim();
  return (
    name: entry.name,
    summary: entry.summary.isEmpty ? extra : '${entry.summary}\n\n$extra',
    role: entry.role,
    need: entry.need,
    note: entry.note,
    referenceSummary: entry.referenceSummary,
  );
}

ParsedCharacterEntry _prependCharacterGroup(
  ParsedCharacterEntry entry,
  String? group,
) {
  if (group == null) return entry;
  final line = '- 分组：${group.trim()}';
  if (entry.summary.split('\n').any((item) => item.trim() == line)) {
    return entry;
  }
  return (
    name: entry.name,
    summary: entry.summary.isEmpty ? line : '$line\n\n${entry.summary}',
    role: entry.role,
    need: entry.need,
    note: entry.note,
    referenceSummary: entry.referenceSummary,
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

String _stripLeadingSameNameHeading(String content, String name) {
  final trimmed = content.trim();
  if (trimmed.isEmpty) return trimmed;
  final lines = trimmed.split('\n');
  final heading = _anyMarkdownHeading.firstMatch(lines.first.trim());
  if (heading == null) return trimmed;
  final title = _cleanInlineMarkdown(heading.group(2)!).trim();
  if (title != _cleanInlineMarkdown(name).trim()) return trimmed;
  return lines.skip(1).join('\n').trim();
}

ParsedCharacterDocument parseCharacterDocument(
  String content, {
  required String fallbackName,
  int? declaredEntryLevel,
  String? singleEntryName,
}) {
  if (singleEntryName != null && singleEntryName.trim().isNotEmpty) {
    if (content.trim().isEmpty) {
      return const ParsedCharacterDocument(entries: [], supplements: []);
    }
    final trimmed = _stripLeadingSameNameHeading(content, singleEntryName);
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
  final unclassifiedRows = <ParsedCharacterUnclassifiedRow>[];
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
    final convertedEntryIndexes = <int>[];
    final pendingNotes = <String>[];
    var handledAnyRow = false;
    for (var rowIndex = 0; rowIndex < table.rows.length; rowIndex++) {
      final row = table.rows[rowIndex];
      if (_isBlankTableKey(row, nameColumn) &&
          !_isNoteOnlyTableRow(table.header, row, nameColumn)) {
        final fallback = _formatTableFallbackRow(
          header: table.header,
          row: row,
          keyColumn: nameColumn,
        );
        if (fallback == null) continue;
        unclassifiedRows.add(
          ParsedCharacterUnclassifiedRow(
            rowNumber: rowIndex + 1,
            summary: _prependSummaryGroup(fallback, table.sectionHeading),
            sectionHeading: table.sectionHeading,
          ),
        );
        handledAnyRow = true;
        continue;
      }
      final parsed = _parseCharacterTableRow(
        header: table.header,
        row: row,
        nameColumn: nameColumn,
        sectionHeading: table.sectionHeading,
      );
      if (parsed != null) {
        var entry = parsed;
        if (pendingNotes.isNotEmpty) {
          entry = _appendCharacterSummary(entry, pendingNotes.join('\n\n'));
          pendingNotes.clear();
        }
        entries.add((lineIndex: table.startLine, order: order++, entry: entry));
        convertedEntryIndexes.add(entries.length - 1);
        handledAnyRow = true;
        continue;
      }
      final fallback = _formatTableFallbackRow(
        header: table.header,
        row: row,
        keyColumn: nameColumn,
      );
      if (fallback == null) continue;
      if (convertedEntryIndexes.isNotEmpty) {
        final index = convertedEntryIndexes.last;
        final current = entries[index];
        entries[index] = (
          lineIndex: current.lineIndex,
          order: current.order,
          entry: _appendCharacterSummary(current.entry, fallback),
        );
      } else {
        pendingNotes.add(fallback);
      }
    }
    if (handledAnyRow &&
        pendingNotes.isNotEmpty &&
        unclassifiedRows.isNotEmpty) {
      final last = unclassifiedRows.last;
      final note = pendingNotes.join('\n\n');
      unclassifiedRows[unclassifiedRows.length -
          1] = ParsedCharacterUnclassifiedRow(
        rowNumber: last.rowNumber,
        summary: last.summary.isEmpty ? note : '${last.summary}\n\n$note',
        sectionHeading: last.sectionHeading,
      );
      pendingNotes.clear();
    }
    if (handledAnyRow) characterTables.add(table);
  }

  final h2 = headings
      .where(
        (heading) =>
            heading.level == 2 &&
            !_genericDocumentHeading.hasMatch(heading.title.trim()),
      )
      .toList();
  final h3 = headings
      .where(
        (heading) =>
            heading.level == 3 &&
            !_isRelationshipNoteHeading(headings, lines, heading),
      )
      .toList();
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
      if (_isRelationshipNoteHeading(headings, lines, heading)) {
        continue;
      }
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
      final parsedEntry = _toCharacterEntry(
        heading.title,
        rawBody,
        entryLevel: entryLevel,
      );
      entries.add((
        lineIndex: heading.lineIndex,
        order: order++,
        entry: _prependCharacterGroup(
          parsedEntry,
          _headingGroupPathForLine(
            headings,
            heading.lineIndex,
            entryLevel: entryLevel,
          ),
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
  final headingStack = <_HeadingLine>[];
  final bodyLines = <String>[];

  String orphanHeadingPath() {
    final titles = <String>[];
    for (final heading in headingStack) {
      if (heading.level < 2) continue;
      final title = heading.title.trim();
      if (title.isEmpty) continue;
      if (_genericDocumentHeading.hasMatch(title)) continue;
      titles.add(title);
    }
    return titles.join('\n');
  }

  void flushOuterSection() {
    final body = bodyLines.join('\n').trim();
    bodyLines.clear();
    if (body.isEmpty) return;
    final title = orphanHeadingPath();
    orphanSections.add(title.isEmpty ? body : '$title\n$body');
  }

  for (var i = 0; i < lines.length; i++) {
    if (coveredLines[i]) {
      flushOuterSection();
      headingStack.clear();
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
      while (headingStack.isNotEmpty && headingStack.last.level >= level) {
        headingStack.removeLast();
      }
      headingStack.add(_HeadingLine(level: level, title: title, lineIndex: i));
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
    unclassifiedRows: unclassifiedRows,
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
  String? titleOverride,
}) {
  final String title;
  if (titleOverride != null) {
    title = titleOverride.trim();
    if (title.isEmpty) return null;
  } else {
    final rawTitle = _cellAt(row, titleColumn);
    if (rawTitle.isEmpty || _tablePlaceholderValue.hasMatch(rawTitle)) {
      return null;
    }
    title = _cleanInlineMarkdown(rawTitle);
    if (title.isEmpty) return null;
    if (!_looksLikeWorldEntryTitle(title)) return null;
  }
  final summaryParts = <String>[];
  final extraLines = <String>[];
  var type = '';
  var location = '';
  var detail = '';
  var ruleSummary = '';
  var referenceSummary = '';

  final columnCount = header.length > row.length ? header.length : row.length;
  for (var i = 0; i < columnCount; i++) {
    if (i == titleColumn) continue;
    final label = i < header.length ? header[i].trim() : '';
    final value = _cellAt(row, i);
    if (value.isEmpty || _tablePlaceholderValue.hasMatch(value)) continue;
    if (i >= header.length || label.isEmpty) {
      extraLines.add('- $value');
      continue;
    }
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

ParsedWorldEntry _appendWorldSummary(ParsedWorldEntry entry, String addition) {
  final extra = addition.trim();
  return (
    title: entry.title,
    summary: entry.summary.isEmpty ? extra : '${entry.summary}\n\n$extra',
    type: entry.type,
    location: entry.location,
    detail: entry.detail,
    ruleSummary: entry.ruleSummary,
    referenceSummary: entry.referenceSummary,
  );
}

ParsedWorldEntry _prependWorldGroup(ParsedWorldEntry entry, String? group) {
  if (group == null) return entry;
  final line = '- 分组：${group.trim()}';
  if (entry.summary.split('\n').any((item) => item.trim() == line)) {
    return entry;
  }
  return (
    title: entry.title,
    summary: entry.summary.isEmpty ? line : '$line\n\n${entry.summary}',
    type: entry.type,
    location: entry.location,
    detail: entry.detail,
    ruleSummary: entry.ruleSummary,
    referenceSummary: entry.referenceSummary,
  );
}

ParsedWorldEntry _appendWorldGroupNote(ParsedWorldEntry entry, String note) {
  final trimmed = note.trim();
  if (trimmed.isEmpty) return entry;
  final line = '- 分组说明：$trimmed';
  if (entry.summary.contains(trimmed)) return entry;
  return _appendWorldSummary(entry, line);
}

({String summary, String? groupPath, String? groupNote})
_splitLegacyWorldGroupMeta(String summary) {
  final normalized = summary.replaceAll('\r\n', '\n');
  final lines = normalized.split('\n');
  String? groupPath;
  var noteLineIndex = -1;
  for (var i = 0; i < lines.length; i++) {
    final trimmed = lines[i].trim();
    if (groupPath == null && trimmed.startsWith('- 分组：')) {
      final value = trimmed.substring('- 分组：'.length).trim();
      if (value.isNotEmpty) groupPath = value;
    }
    if (trimmed.startsWith('- 分组说明：')) {
      noteLineIndex = i;
      break;
    }
  }
  if (groupPath == null || noteLineIndex < 0) {
    return (summary: summary, groupPath: null, groupNote: null);
  }
  final firstNoteLine = lines[noteLineIndex]
      .trim()
      .substring('- 分组说明：'.length)
      .trim();
  final note = [
    firstNoteLine,
    ...lines.sublist(noteLineIndex + 1),
  ].join('\n').trim();
  if (note.isEmpty) {
    return (summary: summary, groupPath: null, groupNote: null);
  }
  final stripped = lines.sublist(0, noteLineIndex).join('\n').trim();
  return (summary: stripped, groupPath: groupPath, groupNote: note);
}

bool _isInformativeSourceLabel(String raw) {
  final name = _cleanInlineMarkdown(raw).trim();
  if (name.isEmpty) return false;
  if (_genericDocumentHeading.hasMatch(name)) return false;
  if (_isGenericCharacterSectionHeading(name)) return false;
  if (_isCharacterDirectoryGuideName(name)) return false;
  return true;
}

List<ParsedWorldEntry> parseWorldEntries(
  String content, {
  required String fallbackTitle,
  int? declaredEntryLevel,
  String? singleEntryTitle,
  String? sourceFileTitle,
  bool detailedOutline = false,
}) {
  final document = parseWorldDocument(
    content,
    fallbackTitle: fallbackTitle,
    declaredEntryLevel: declaredEntryLevel,
    singleEntryTitle: singleEntryTitle,
    sourceFileTitle: sourceFileTitle,
    detailedOutline: detailedOutline,
  );
  return [
    ...document.entries,
    for (final row in document.unclassifiedRows) row.entry,
  ];
}

ParsedWorldDocument parseWorldDocument(
  String content, {
  required String fallbackTitle,
  int? declaredEntryLevel,
  String? singleEntryTitle,
  String? sourceFileTitle,
  bool separateGroupNotes = false,
  bool detailedOutline = false,
}) {
  if (singleEntryTitle != null && singleEntryTitle.trim().isNotEmpty) {
    if (content.trim().isEmpty) return const ParsedWorldDocument(entries: []);
    final trimmed = _stripLeadingSameNameHeading(content, singleEntryTitle);
    final title = singleEntryTitle.trim();
    var entry = _toWorldEntry(title, trimmed, entryLevel: 2);
    final source = sourceFileTitle?.trim() ?? '';
    if (source.isNotEmpty &&
        source != title &&
        _isInformativeSourceLabel(source)) {
      entry = _prependWorldGroup(entry, source);
    }
    return ParsedWorldDocument(entries: [entry]);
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
  final unclassifiedRows = <ParsedWorldUnclassifiedRow>[];
  final groupMap = <String, ParsedWorldGroup>{};
  var order = 0;

  void recordGroup(String title, String note, int lineIndex) {
    final cleanTitle = title.trim();
    final cleanNote = note.trim();
    if (cleanTitle.isEmpty || cleanNote.isEmpty) return;
    final existing = groupMap[cleanTitle];
    if (existing == null) {
      groupMap[cleanTitle] = ParsedWorldGroup(
        title: cleanTitle,
        note: cleanNote,
        lineIndex: lineIndex,
      );
      return;
    }
    if (existing.note == cleanNote || existing.note.contains(cleanNote)) return;
    groupMap[cleanTitle] = ParsedWorldGroup(
      title: cleanTitle,
      note: '${existing.note}\n\n$cleanNote',
      lineIndex: existing.lineIndex < lineIndex
          ? existing.lineIndex
          : lineIndex,
    );
  }

  final markdownTableLines = <int>{};
  for (final table in tables) {
    for (var line = table.startLine; line < table.endLine; line++) {
      markdownTableLines.add(line);
    }
  }
  final claimedParentNoteLines = <int>{};
  ({String text, List<int> lines, List<ParsedWorldGroup> groups})
  parentNotesForLine(int lineIndex) {
    final ancestors = <int>[];
    for (var i = 0; i < headings.length; i++) {
      final heading = headings[i];
      if (heading.lineIndex >= lineIndex) {
        if (heading.lineIndex == lineIndex) {
          while (ancestors.isNotEmpty &&
              headings[ancestors.last].level >= heading.level) {
            ancestors.removeLast();
          }
        }
        break;
      }
      while (ancestors.isNotEmpty &&
          headings[ancestors.last].level >= heading.level) {
        ancestors.removeLast();
      }
      ancestors.add(i);
    }
    final texts = <String>[];
    final usedLines = <int>[];
    final groups = <ParsedWorldGroup>[];
    for (var position = 0; position < ancestors.length; position++) {
      final ancestorIndex = ancestors[position];
      final heading = headings[ancestorIndex];
      if (_genericDocumentHeading.hasMatch(heading.title.trim()) ||
          _isGenericCharacterSectionHeading(heading.title) ||
          _looksLikeNoteLabel(heading.title)) {
        continue;
      }
      var blockEnd = lines.length;
      for (var next = ancestorIndex + 1; next < headings.length; next++) {
        if (headings[next].level <= heading.level) {
          blockEnd = headings[next].lineIndex;
          break;
        }
      }
      final bodyLines = <String>[];
      final bodyLineIndexes = <int>[];
      var line = heading.lineIndex + 1;
      while (line < blockEnd) {
        final headingMatch = _anyMarkdownHeading.firstMatch(lines[line].trim());
        if (headingMatch != null) {
          final level = headingMatch.group(1)!.length;
          var nextLine = line + 1;
          while (nextLine < blockEnd) {
            final nestedMatch = _anyMarkdownHeading.firstMatch(
              lines[nextLine].trim(),
            );
            if (nestedMatch != null && nestedMatch.group(1)!.length <= level) {
              break;
            }
            nextLine++;
          }
          line = nextLine;
          continue;
        }
        if (!markdownTableLines.contains(line)) {
          bodyLines.add(lines[line].trimRight());
          bodyLineIndexes.add(line);
        }
        line++;
      }
      final direct = bodyLines
          .join('\n')
          .replaceAll(_blankBoundaryLines, '')
          .trim();
      if (direct.isNotEmpty) {
        texts.add(direct);
        usedLines.addAll(bodyLineIndexes);
        final groupTitle = _groupPathFromTitles([
          for (final index in ancestors.take(position + 1))
            headings[index].title,
        ]);
        if (groupTitle != null) {
          groups.add(
            ParsedWorldGroup(
              title: groupTitle,
              note: direct,
              lineIndex: heading.lineIndex,
            ),
          );
        }
      }
    }
    return (text: texts.join('\n\n'), lines: usedLines, groups: groups);
  }

  final worldTables = <_MarkdownTable>[];
  final sourceLabel = fallbackTitle.trim().isEmpty
      ? '设定资料'
      : fallbackTitle.trim();
  for (final table in tables) {
    final titleColumn = _findTableColumn(
      table.header,
      const ['名称', '标题', '地名', '设定名', '条目', '项目', '节点', 'title', 'name'],
      const ['名称', '标题', '地名', '设定名'],
    );
    if (titleColumn < 0) continue;
    final tableParentNotes = parentNotesForLine(table.startLine);
    final convertedEntryIndexes = <int>[];
    final pendingNotes = <String>[];
    var handledAnyRow = false;
    for (var rowIndex = 0; rowIndex < table.rows.length; rowIndex++) {
      final row = table.rows[rowIndex];
      if (_isBlankTableKey(row, titleColumn) &&
          !_isNoteOnlyTableRow(table.header, row, titleColumn)) {
        final fallback = _formatTableFallbackRow(
          header: table.header,
          row: row,
          keyColumn: titleColumn,
        );
        if (fallback == null) continue;
        final unclassified = _parseWorldTableRow(
          header: table.header,
          row: row,
          titleColumn: titleColumn,
          sectionHeading: table.sectionHeading,
          titleOverride: '未命名设定（$sourceLabel·第 ${rowIndex + 1} 行）',
        );
        if (unclassified == null) continue;
        unclassifiedRows.add(
          ParsedWorldUnclassifiedRow(
            rowNumber: rowIndex + 1,
            summary: _prependSummaryGroup(fallback, table.sectionHeading),
            entry: separateGroupNotes
                ? unclassified
                : _appendWorldGroupNote(unclassified, tableParentNotes.text),
            sectionHeading: table.sectionHeading,
          ),
        );
        handledAnyRow = true;
        continue;
      }
      final parsed = _parseWorldTableRow(
        header: table.header,
        row: row,
        titleColumn: titleColumn,
        sectionHeading: table.sectionHeading,
      );
      if (parsed != null) {
        var entry = parsed;
        if (pendingNotes.isNotEmpty) {
          entry = _appendWorldSummary(entry, pendingNotes.join('\n\n'));
          pendingNotes.clear();
        }
        if (!separateGroupNotes) {
          entry = _appendWorldGroupNote(entry, tableParentNotes.text);
        }
        entries.add((lineIndex: table.startLine, order: order++, entry: entry));
        convertedEntryIndexes.add(entries.length - 1);
        handledAnyRow = true;
        continue;
      }
      final fallback = _formatTableFallbackRow(
        header: table.header,
        row: row,
        keyColumn: titleColumn,
      );
      if (fallback == null) continue;
      if (convertedEntryIndexes.isNotEmpty) {
        final index = convertedEntryIndexes.last;
        final current = entries[index];
        entries[index] = (
          lineIndex: current.lineIndex,
          order: current.order,
          entry: _appendWorldSummary(current.entry, fallback),
        );
      } else {
        pendingNotes.add(fallback);
      }
    }
    if (handledAnyRow &&
        pendingNotes.isNotEmpty &&
        unclassifiedRows.isNotEmpty) {
      final last = unclassifiedRows.last;
      final note = pendingNotes.join('\n\n');
      unclassifiedRows[unclassifiedRows.length -
          1] = ParsedWorldUnclassifiedRow(
        rowNumber: last.rowNumber,
        summary: last.summary.isEmpty ? note : '${last.summary}\n\n$note',
        entry: _appendWorldSummary(last.entry, note),
        sectionHeading: last.sectionHeading,
      );
      pendingNotes.clear();
    }
    if (handledAnyRow) {
      if (separateGroupNotes) {
        for (final group in tableParentNotes.groups) {
          recordGroup(group.title, group.note, group.lineIndex);
        }
      }
      worldTables.add(table);
      claimedParentNoteLines.addAll(tableParentNotes.lines);
    }
  }

  final entryLevel =
      declaredEntryLevel ??
      _inferWorldEntryLevel(headings, detailedOutline: detailedOutline);
  final detailedChapterHeadings = declaredEntryLevel == null && detailedOutline
      ? _detailedOutlineChapterHeadings(headings)
      : null;

  final orphanSections = <({int lineIndex, String text})>[];
  var firstOrphanLine = lines.length;

  if (detailedChapterHeadings != null || entryLevel != null) {
    final entryHeadings =
        <({int headingIndex, _HeadingLine heading, int level})>[];
    for (var i = 0; i < headings.length; i++) {
      final heading = headings[i];
      if (detailedChapterHeadings != null) {
        if (!detailedChapterHeadings.contains(heading)) continue;
      } else if (heading.level != entryLevel) {
        continue;
      }
      entryHeadings.add((
        headingIndex: i,
        heading: heading,
        level: heading.level,
      ));
    }
    final coveredLines = List<bool>.filled(lines.length, false);
    for (final entryHeading in entryHeadings) {
      final heading = entryHeading.heading;
      final level = entryHeading.level;
      var endLine = lines.length;
      for (
        var next = entryHeading.headingIndex + 1;
        next < headings.length;
        next++
      ) {
        if (headings[next].level <= level) {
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
            text: '${'#' * level} ${heading.title}\n\n${rawBody.trim()}',
          ));
        }
        continue;
      }
      final parsedEntry = _toWorldEntry(
        heading.title,
        contentStart < endLine
            ? lines.sublist(contentStart, endLine).join('\n').trim()
            : '',
        entryLevel: level,
      );
      final parentNotes = parentNotesForLine(heading.lineIndex);
      claimedParentNoteLines.addAll(parentNotes.lines);
      if (separateGroupNotes) {
        for (final group in parentNotes.groups) {
          recordGroup(group.title, group.note, group.lineIndex);
        }
      }
      var parsedWorldEntry = _prependWorldGroup(
        parsedEntry,
        _headingGroupPathForLine(
          headings,
          heading.lineIndex,
          entryLevel: level,
        ),
      );
      if (!separateGroupNotes) {
        parsedWorldEntry = _appendWorldGroupNote(
          parsedWorldEntry,
          parentNotes.text,
        );
      }
      entries.add((
        lineIndex: heading.lineIndex,
        order: order++,
        entry: parsedWorldEntry,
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
      if (coveredLines[i] ||
          claimedParentNoteLines.contains(i) ||
          tableLines.contains(i)) {
        continue;
      }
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
    return ParsedWorldDocument(
      entries: [_toWorldEntry(fallbackTitle, content.trim(), entryLevel: 2)],
    );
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

  if (entries.isEmpty && unclassifiedRows.isEmpty) {
    return ParsedWorldDocument(
      entries: [_toWorldEntry(fallbackTitle, content.trim(), entryLevel: 2)],
    );
  }
  entries.sort((a, b) {
    final line = a.lineIndex.compareTo(b.lineIndex);
    return line != 0 ? line : a.order.compareTo(b.order);
  });
  if (separateGroupNotes) {
    for (var i = 0; i < entries.length; i++) {
      final item = entries[i];
      final legacy = _splitLegacyWorldGroupMeta(item.entry.summary);
      if (legacy.groupPath == null || legacy.groupNote == null) continue;
      final title = legacy.groupPath!.trim();
      final note = legacy.groupNote!.trim();
      final existing = groupMap[title];
      if (existing != null && !existing.note.contains(note)) continue;
      if (existing == null) {
        recordGroup(title, note, item.lineIndex);
      }
      entries[i] = (
        lineIndex: item.lineIndex,
        order: item.order,
        entry: (
          title: item.entry.title,
          summary: legacy.summary,
          type: item.entry.type,
          location: item.entry.location,
          detail: item.entry.detail,
          ruleSummary: item.entry.ruleSummary,
          referenceSummary: item.entry.referenceSummary,
        ),
      );
    }
  }
  final parsedGroups = groupMap.values.toList()
    ..sort((a, b) {
      final line = a.lineIndex.compareTo(b.lineIndex);
      return line != 0 ? line : a.title.compareTo(b.title);
    });
  final informativeSource = _isInformativeSourceLabel(fallbackTitle);
  final parsedEntries = [for (final item in entries) item.entry];
  return ParsedWorldDocument(
    entries: [
      for (final entry in parsedEntries)
        if (informativeSource &&
            entry.title.trim() != sourceLabel &&
            !entry.summary
                .split('\n')
                .any((line) => line.trim().startsWith('- 分组：')))
          _prependWorldGroup(entry, sourceLabel)
        else
          entry,
    ],
    unclassifiedRows: unclassifiedRows,
    groups: parsedGroups,
  );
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
  final outlineSummary = outlineTexts
      .map(_outlineSynopsis)
      .where((text) => text.isNotEmpty)
      .join('\n\n');
  final projectSummary = outlineSummary.isNotEmpty
      ? outlineSummary
      : detailedOutlineTexts.firstWhere(
          (text) => text.isNotEmpty,
          orElse: () => '',
        );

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
  final characterUnclassifiedRows =
      <({String sourceLabel, ParsedCharacterUnclassifiedRow row})>[];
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
    for (final row in parsed.unclassifiedRows) {
      characterUnclassifiedRows.add((sourceLabel: item.fallbackName, row: row));
    }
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
    final parsed = parseWorldDocument(
      item.content,
      fallbackTitle: item.fallbackName,
      declaredEntryLevel: item.declaredEntryLevel,
      singleEntryTitle:
          item.singleEntry && item.role == ImportedDocumentRole.worldSetting
          ? item.fallbackName
          : null,
      sourceFileTitle: _stripExtension(item.sourceName),
      separateGroupNotes: isDetailed,
      detailedOutline: isDetailed,
    );
    final pendingGroups = List<ParsedWorldGroup>.from(parsed.groups);
    String? groupPathFromSummary(String summary) {
      for (final line in summary.replaceAll('\r\n', '\n').split('\n')) {
        final trimmed = line.trim();
        if (trimmed.startsWith('- 分组：')) {
          final value = trimmed.substring('- 分组：'.length).trim();
          if (value.isNotEmpty) return value;
        }
      }
      return null;
    }

    void addPendingGroupsForPath(String? path) {
      if (!isDetailed || pendingGroups.isEmpty) return;
      final matched = <ParsedWorldGroup>[];
      for (final group in pendingGroups) {
        final title = group.title.trim();
        if (path != null && (path == title || path.startsWith('$title / '))) {
          matched.add(group);
        }
      }
      for (final group in matched) {
        pendingGroups.remove(group);
        worldEntries.add((
          title: group.title,
          summary: group.note,
          type: '细纲分组',
          location: '',
          detail: '',
          ruleSummary: '',
          referenceSummary: '',
        ));
      }
    }

    for (final entry in parsed.entries) {
      addPendingGroupsForPath(groupPathFromSummary(entry.summary));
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
    for (final row in parsed.unclassifiedRows) {
      addPendingGroupsForPath(row.sectionHeading);
      final entry = row.entry;
      worldEntries.add((
        title: entry.title,
        summary: entry.summary,
        type: entry.type.isNotEmpty
            ? entry.type
            : (isDetailed ? '待归类细纲' : '待归类设定'),
        location: entry.location,
        detail: entry.detail,
        ruleSummary: entry.ruleSummary,
        referenceSummary: entry.referenceSummary,
      ));
    }
    for (final group in pendingGroups) {
      worldEntries.add((
        title: group.title,
        summary: group.note,
        type: '细纲分组',
        location: '',
        detail: '',
        ruleSummary: '',
        referenceSummary: '',
      ));
    }
  }
  final usedUnclassifiedTitles = <String>{
    for (final entry in worldEntries) entry.title,
  };
  String uniqueUnclassifiedTitle(String base) {
    var title = base;
    var suffix = 2;
    while (!usedUnclassifiedTitles.add(title)) {
      title = '$base（$suffix）';
      suffix++;
    }
    return title;
  }

  for (final pending in characterUnclassifiedRows) {
    final source = pending.sourceLabel.trim().isEmpty
        ? '人物设定'
        : pending.sourceLabel.trim();
    final row = pending.row;
    worldEntries.add((
      title: uniqueUnclassifiedTitle('未命名人物（$source·第 ${row.rowNumber} 行）'),
      summary: row.summary,
      type: '待归类人物',
      location: '',
      detail: '',
      ruleSummary: '',
      referenceSummary: '',
    ));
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
  final createdSourcePaths = <String>[];
  final volumeChapterCounts = <String, int>{};
  await reportStage(
    allChapters.isEmpty ? '正在整理作品资料…' : '正在导入正文（共 ${allChapters.length} 章）…',
    force: true,
  );
  for (var i = 0; i < allChapters.length; i++) {
    final chapter = allChapters[i];
    final volume = chapter.volumeTitle.trim();
    final int labelIndex;
    if (volume.isEmpty) {
      labelIndex = i;
    } else {
      final volumeKey = sceneVolumeKey(volume);
      final nextIndex = volumeChapterCounts[volumeKey] ?? 0;
      volumeChapterCounts[volumeKey] = nextIndex + 1;
      labelIndex = nextIndex;
    }
    final scene = workspaceStore.createSceneInProject(
      project.id,
      chapter.title,
      chapterLabel: _resolvedChapterLabel(chapter, labelIndex),
      summary: chapterSummaries[i],
      volumeTitle: volume,
      reusePlaceholder: createdScenes.isEmpty,
    );
    if (scene != null) {
      createdScenes.add(scene);
      createdBodies.add(chapter.body);
      createdSourcePaths.add(chapter.sourcePath.trim());
      await draftStore.importTextForScope(
        sceneScopeId: '${project.id}::${scene.id}',
        text: chapter.body,
      );
    }
    completedSteps++;
    await reportStage('正在导入正文（${i + 1}/${allChapters.length} 章）…');
  }

  if (createdScenes.isNotEmpty) {
    final first = createdScenes.first;
    workspaceStore.updateProjectCurrentScene(
      projectId: project.id,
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
      projectId: project.id,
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
      projectId: project.id,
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

  _restoreSceneOutlineStates(
    workspaceStore: workspaceStore,
    states: plan.sceneOutlineStates,
    createdScenes: createdScenes,
    createdSourcePaths: createdSourcePaths,
  );

  var annotationCount = 0;
  var authorSkippedAnnotationCount = 0;
  var unmatchedAnnotationCount = 0;
  final invalidAnnotationCount = plan.invalidAnnotationCount;
  var processedAnnotations = 0;
  if (quickMarkStore != null) {
    if (plan.annotationScenes.isNotEmpty) {
      await reportStage('正在恢复批改标注（共 $annotationTotal 条）…', force: true);
      for (
        var bundleIndex = 0;
        bundleIndex < plan.annotationScenes.length;
        bundleIndex++
      ) {
        final bundle = plan.annotationScenes[bundleIndex];
        final sceneIndex = _findTargetScene(
          createdScenes,
          manuscriptPath: bundle.manuscriptPath,
          sourcePaths: createdSourcePaths,
        );
        if (sceneIndex == null) {
          for (
            var annotationIndex = 0;
            annotationIndex < bundle.annotations.length;
            annotationIndex++
          ) {
            final selectionKey = importedAnnotationPlacementKey(
              bundleIndex,
              annotationIndex,
            );
            if (plan.annotationPlacementSelections.containsKey(selectionKey) &&
                plan.annotationPlacementSelections[selectionKey] == null) {
              authorSkippedAnnotationCount++;
            } else {
              unmatchedAnnotationCount++;
            }
          }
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
        for (
          var annotationIndex = 0;
          annotationIndex < bundle.annotations.length;
          annotationIndex++
        ) {
          final record = bundle.annotations[annotationIndex];
          final selectionKey = importedAnnotationPlacementKey(
            bundleIndex,
            annotationIndex,
          );
          final target = _resolveImportedAnnotationTarget(
            documentText,
            record: record,
            selectionKey: selectionKey,
            selections: plan.annotationPlacementSelections,
          );
          if (target != null) {
            final category = QuickMarkCategory.values.byName(record.category);
            final status = QuickMarkStatus.values.byName(record.status);
            await quickMarkStore.importAnnotation(
              sceneScopeId: sceneScopeId,
              category: category,
              note: record.note,
              status: status,
              documentText: documentText,
              startOffset: target.startOffset,
              endOffset: target.endOffset,
              createdAtMs: record.createdAtMs,
              updatedAtMs: record.updatedAtMs,
              anchorBuilder: (id, scopeId) => _buildImportedAnnotationAnchor(
                id: id,
                sceneScopeId: scopeId,
                documentText: documentText,
                record: record,
                target: target,
              ),
            );
            annotationCount++;
          } else if (plan.annotationPlacementSelections.containsKey(
                selectionKey,
              ) &&
              plan.annotationPlacementSelections[selectionKey] == null) {
            authorSkippedAnnotationCount++;
          } else {
            unmatchedAnnotationCount++;
          }
          processedAnnotations++;
          completedSteps++;
          await reportStage(
            '正在恢复批改标注（$processedAnnotations/$annotationTotal 条）…',
          );
        }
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
        manuscriptPath: bundle.manuscriptPath,
        sourcePaths: createdSourcePaths,
      );
      if (sceneIndex == null) {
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
    skippedAnnotationCount:
        authorSkippedAnnotationCount +
        unmatchedAnnotationCount +
        invalidAnnotationCount,
    authorSkippedAnnotationCount: authorSkippedAnnotationCount,
    unmatchedAnnotationCount: unmatchedAnnotationCount,
    invalidAnnotationCount: invalidAnnotationCount,
    invalidSubSceneCount: plan.invalidSubSceneCount,
    invalidReviewEntryCount: plan.invalidReviewEntryCount,
    invalidDialogueOverrideCount: plan.invalidDialogueOverrideCount,
    unresolvedStructureCount: plan.unresolvedStructureCount,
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
  required String manuscriptPath,
  required List<String> sourcePaths,
  Set<int> excluded = const {},
}) {
  return _findUniqueImportTarget(
    length: scenes.length,
    manuscriptPath: manuscriptPath,
    excluded: excluded,
    sourcePathAt: (index) => sourcePaths[index],
  );
}

int? _findUniqueImportTarget({
  required int length,
  required String manuscriptPath,
  required String Function(int index) sourcePathAt,
  Set<int> excluded = const {},
}) {
  final path = manuscriptPath.trim();
  if (path.isEmpty) return null;
  int? matched;
  for (var i = 0; i < length; i++) {
    if (excluded.contains(i)) continue;
    if (sourcePathAt(i).trim() != path) continue;
    if (matched != null) return null;
    matched = i;
  }
  return matched;
}

String _worldNodeRefKey(ImportedWorldNodeRef ref) =>
    '${ref.title.trim()}\u0000${ref.type.trim()}\u0000${ref.occurrence}';

void _restoreSceneOutlineStates({
  required AppWorkspaceStore workspaceStore,
  required List<ImportedSceneOutlineState> states,
  required List<SceneRecord> createdScenes,
  required List<String> createdSourcePaths,
}) {
  if (states.isEmpty || createdScenes.isEmpty) return;
  final worldNodes = workspaceStore.worldNodes;
  final nodesByRef = <String, WorldNodeRecord>{};
  final occurrences = <String, int>{};
  for (final node in worldNodes) {
    final baseKey = '${node.title.trim()}\u0000${node.type.trim()}';
    final occurrence = occurrences[baseKey] ?? 0;
    occurrences[baseKey] = occurrence + 1;
    nodesByRef['$baseKey\u0000$occurrence'] = node;
  }
  final usedSceneIndexes = <int>{};
  final currentLinkedSceneIds = <String, Set<String>>{
    for (final node in worldNodes) node.id: node.linkedSceneIds.toSet(),
  };
  for (final state in states) {
    final sceneIndex = _findTargetScene(
      createdScenes,
      manuscriptPath: state.manuscriptPath,
      sourcePaths: createdSourcePaths,
      excluded: usedSceneIndexes,
    );
    if (sceneIndex == null) continue;
    usedSceneIndexes.add(sceneIndex);
    final scene = createdScenes[sceneIndex];
    final desiredLinkedNodeIds = <String>{};
    for (final ref in state.linkedWorldNodes) {
      final node = nodesByRef[_worldNodeRefKey(ref)];
      if (node != null) desiredLinkedNodeIds.add(node.id);
    }
    for (final node in worldNodes) {
      final linkedSet = currentLinkedSceneIds[node.id]!;
      final shouldLink = desiredLinkedNodeIds.contains(node.id);
      final isLinked = linkedSet.contains(scene.id);
      if (shouldLink == isLinked) continue;
      workspaceStore.setWorldNodeSceneLinked(
        nodeId: node.id,
        sceneId: scene.id,
        linked: shouldLink,
      );
      if (shouldLink) {
        linkedSet.add(scene.id);
      } else {
        linkedSet.remove(scene.id);
      }
    }
    final pinnedRef = state.pinnedOutlineNode;
    final pinnedNode = pinnedRef == null
        ? null
        : nodesByRef[_worldNodeRefKey(pinnedRef)];
    final desiredPinnedId = pinnedNode?.id;
    final currentPinnedId = workspaceStore.pinnedOutlineNodeIdForScene(
      scene.id,
    );
    if (desiredPinnedId != currentPinnedId) {
      workspaceStore.setPinnedOutlineNodeId(
        sceneId: scene.id,
        nodeId: desiredPinnedId,
      );
    }
  }
}

ImportedTextRangeInspection inspectImportedTextRange(
  String documentText, {
  required String quotedText,
  required int startOffset,
  required int endOffset,
  bool trustOffsets = true,
}) {
  if (quotedText.isEmpty) return const ImportedTextRangeInspection();
  if (trustOffsets &&
      startOffset >= 0 &&
      endOffset <= documentText.length &&
      startOffset < endOffset &&
      documentText.substring(startOffset, endOffset) == quotedText) {
    return ImportedTextRangeInspection(
      exactStart: startOffset,
      exactEnd: endOffset,
    );
  }
  final candidates = <ImportedTextRangeCandidate>[];
  for (
    var found = documentText.indexOf(quotedText);
    found >= 0;
    found = documentText.indexOf(quotedText, found + 1)
  ) {
    final end = found + quotedText.length;
    candidates.add(
      ImportedTextRangeCandidate(
        startOffset: found,
        endOffset: end,
        snippet: _textRangeCandidateSnippet(documentText, found, end),
      ),
    );
  }
  return ImportedTextRangeInspection(candidates: List.unmodifiable(candidates));
}

String _textRangeCandidateSnippet(String text, int start, int end) {
  const radius = 28;
  final beforeStart = start > radius ? start - radius : 0;
  final afterEnd = end + radius < text.length ? end + radius : text.length;
  String collapse(String raw) => raw.replaceAll(RegExp(r'\s+'), ' ');
  final before = collapse(text.substring(beforeStart, start));
  final match = collapse(text.substring(start, end));
  final after = collapse(text.substring(end, afterEnd));
  final prefix = beforeStart > 0 ? '…' : '';
  final suffix = afterEnd < text.length ? '…' : '';
  return '$prefix$before【$match】$after$suffix';
}

final class _ImportedAnnotationTarget {
  const _ImportedAnnotationTarget({
    required this.startOffset,
    required this.endOffset,
    this.resolvedQuotedText,
    this.resolvedStartOffset,
    this.resolvedEndOffset,
    this.finalQuotedText,
    this.historicalOnly = false,
  });

  final int startOffset;
  final int endOffset;
  final String? resolvedQuotedText;
  final int? resolvedStartOffset;
  final int? resolvedEndOffset;
  final String? finalQuotedText;
  final bool historicalOnly;
}

_ImportedAnnotationTarget? _resolveImportedAnnotationTarget(
  String documentText, {
  required ImportedAnnotationRecord record,
  required String selectionKey,
  required Map<String, int?> selections,
}) {
  if (selections.containsKey(selectionKey) &&
      selections[selectionKey] == null) {
    return null;
  }
  bool matchesSpan(int start, int end, String text) =>
      start >= 0 &&
      end <= documentText.length &&
      end >= start &&
      documentText.substring(start, end) == text;
  final resolvedText = record.resolvedQuotedText;
  final resolvedStart = record.resolvedStartOffset;
  final resolvedEnd = record.resolvedEndOffset;
  if (resolvedText != null && resolvedStart != null && resolvedEnd != null) {
    if (matchesSpan(resolvedStart, resolvedEnd, resolvedText)) {
      return _ImportedAnnotationTarget(
        startOffset: resolvedStart,
        endOffset: resolvedEnd,
        resolvedQuotedText: resolvedText,
        resolvedStartOffset: resolvedStart,
        resolvedEndOffset: resolvedEnd,
        finalQuotedText: resolvedText,
      );
    }
    if (record.status == 'resolved') {
      return _ImportedAnnotationTarget(
        startOffset: record.startOffset,
        endOffset: record.endOffset,
        finalQuotedText: resolvedText,
        historicalOnly: true,
      );
    }
  }
  if (record.status == 'resolved') {
    final oldExact =
        record.offsetReliable &&
        matchesSpan(record.startOffset, record.endOffset, record.quotedText);
    return _ImportedAnnotationTarget(
      startOffset: record.startOffset,
      endOffset: record.endOffset,
      finalQuotedText: resolvedText,
      historicalOnly: !oldExact,
    );
  }
  final range = _resolveImportedAnnotationRange(
    documentText,
    record: record,
    selectionKey: selectionKey,
    selections: selections,
  );
  if (range == null) return null;
  return _ImportedAnnotationTarget(
    startOffset: range.$1,
    endOffset: range.$2,
    finalQuotedText: resolvedText,
  );
}

ReviewAnchor _buildImportedAnnotationAnchor({
  required String id,
  required String sceneScopeId,
  required String documentText,
  required ImportedAnnotationRecord record,
  required _ImportedAnnotationTarget target,
}) {
  if (target.resolvedStartOffset != null && target.resolvedEndOffset != null) {
    final resolvedText = target.resolvedQuotedText!;
    final isNewText = resolvedText != record.quotedText;
    final base = ReviewAnchor(
      id: id,
      sceneScopeId: sceneScopeId,
      quotedText: record.quotedText,
      prefixContext: '',
      suffixContext: '',
      startOffset: record.startOffset,
      endOffset: record.endOffset,
      sourceVersionHash: ReviewAnchor.hashDocument(documentText),
    );
    return base.withResolvedRange(
      documentText: documentText,
      startOffset: target.resolvedStartOffset!,
      endOffset: target.resolvedEndOffset!,
      resolvedText: isNewText ? resolvedText : null,
    );
  }
  if (target.historicalOnly) {
    return ReviewAnchor(
      id: id,
      sceneScopeId: sceneScopeId,
      quotedText: record.quotedText,
      prefixContext: '',
      suffixContext: '',
      startOffset: record.startOffset,
      endOffset: record.endOffset,
      sourceVersionHash: ReviewAnchor.hashDocument(documentText),
      matchState: AnchorMatchState.needsRelocation,
      finalQuotedText: target.finalQuotedText,
      historicalOnly: true,
    );
  }
  final anchor = ReviewAnchor.fromSelection(
    id: id,
    sceneScopeId: sceneScopeId,
    documentText: documentText,
    startOffset: target.startOffset,
    endOffset: target.endOffset,
  );
  final finalText = target.finalQuotedText;
  if (finalText == null || finalText == anchor.quotedText) return anchor;
  return anchor.copyWith(finalQuotedText: finalText);
}

(int, int)? _resolveImportedAnnotationRange(
  String documentText, {
  required ImportedAnnotationRecord record,
  required String selectionKey,
  required Map<String, int?> selections,
}) {
  final inspection = inspectImportedTextRange(
    documentText,
    quotedText: record.quotedText,
    startOffset: record.startOffset,
    endOffset: record.endOffset,
    trustOffsets: record.offsetReliable,
  );
  if (inspection.exactStart != null && inspection.exactEnd != null) {
    return (inspection.exactStart!, inspection.exactEnd!);
  }
  if (inspection.candidates.length == 1) {
    final candidate = inspection.candidates.single;
    return (candidate.startOffset, candidate.endOffset);
  }
  if (inspection.candidates.length > 1 &&
      selections.containsKey(selectionKey)) {
    final selectedStart = selections[selectionKey]!;
    final selectedEnd = selectedStart + record.quotedText.length;
    if (selectedStart >= 0 &&
        selectedEnd <= documentText.length &&
        selectedStart < selectedEnd &&
        documentText.substring(selectedStart, selectedEnd) ==
            record.quotedText) {
      return (selectedStart, selectedEnd);
    }
  }
  return null;
}

List<ImportedAnnotationPlacementPrompt> findAmbiguousAnnotationPlacements(
  ExternalImportPlan plan,
) {
  if (plan.annotationScenes.isEmpty) return const [];
  final chapters = _plannedImportChapters(plan);
  final prompts = <ImportedAnnotationPlacementPrompt>[];
  for (
    var bundleIndex = 0;
    bundleIndex < plan.annotationScenes.length;
    bundleIndex++
  ) {
    final bundle = plan.annotationScenes[bundleIndex];
    final chapterIndex = _findPlannedChapterIndex(
      chapters,
      manuscriptPath: bundle.manuscriptPath,
    );
    if (chapterIndex == null) continue;
    final body = chapters[chapterIndex].body;
    for (
      var annotationIndex = 0;
      annotationIndex < bundle.annotations.length;
      annotationIndex++
    ) {
      final record = bundle.annotations[annotationIndex];
      final resolvedText = record.resolvedQuotedText;
      final resolvedStart = record.resolvedStartOffset;
      final resolvedEnd = record.resolvedEndOffset;
      final resolvedMatches =
          resolvedText != null &&
          resolvedStart != null &&
          resolvedEnd != null &&
          resolvedStart >= 0 &&
          resolvedEnd >= resolvedStart &&
          resolvedEnd <= body.length &&
          body.substring(resolvedStart, resolvedEnd) == resolvedText;
      if (record.status == 'resolved' || resolvedMatches) {
        continue;
      }
      final inspection = inspectImportedTextRange(
        body,
        quotedText: record.quotedText,
        startOffset: record.startOffset,
        endOffset: record.endOffset,
        trustOffsets: record.offsetReliable,
      );
      if (!inspection.isExact && inspection.candidates.length > 1) {
        prompts.add(
          ImportedAnnotationPlacementPrompt(
            key: importedAnnotationPlacementKey(bundleIndex, annotationIndex),
            sceneTitle: bundle.sceneTitle,
            chapterLabel: bundle.chapterLabel,
            volumeTitle: bundle.volumeTitle,
            note: record.note,
            quotedText: record.quotedText,
            candidates: inspection.candidates,
          ),
        );
      }
    }
  }
  return prompts;
}

class _PlannedImportChapter {
  const _PlannedImportChapter({
    required this.title,
    required this.chapterLabel,
    required this.volumeTitle,
    required this.body,
    required this.sourcePath,
  });

  final String title;
  final String chapterLabel;
  final String volumeTitle;
  final String body;
  final String sourcePath;
}

List<_PlannedImportChapter> _plannedImportChapters(ExternalImportPlan plan) {
  final chapters = <ParsedChapter>[];
  for (final item in plan.items) {
    if (item.role == ImportedDocumentRole.manuscript) {
      chapters.addAll(item.chapters);
    }
  }
  final volumeCounts = <String, int>{};
  final result = <_PlannedImportChapter>[];
  for (var i = 0; i < chapters.length; i++) {
    final chapter = chapters[i];
    final volume = chapter.volumeTitle.trim();
    final int labelIndex;
    if (volume.isEmpty) {
      labelIndex = i;
    } else {
      final volumeKey = sceneVolumeKey(volume);
      final nextIndex = volumeCounts[volumeKey] ?? 0;
      volumeCounts[volumeKey] = nextIndex + 1;
      labelIndex = nextIndex;
    }
    result.add(
      _PlannedImportChapter(
        title: chapter.title.trim(),
        chapterLabel: _resolvedChapterLabel(chapter, labelIndex),
        volumeTitle: volume,
        body: chapter.body,
        sourcePath: chapter.sourcePath.trim(),
      ),
    );
  }
  return result;
}

int? _findPlannedChapterIndex(
  List<_PlannedImportChapter> chapters, {
  required String manuscriptPath,
}) {
  return _findUniqueImportTarget(
    length: chapters.length,
    manuscriptPath: manuscriptPath,
    sourcePathAt: (index) => chapters[index].sourcePath,
  );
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

String normalizeChapterLabel(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final split = splitSceneVolumeFromChapterLabel(trimmed);
  final chapterOnly = SceneLocationParts.fromLabel(
    split.chapterLabel,
  ).chapterLabel.trim();
  if (chapterOnly.isEmpty) return '';
  final chineseMatch = RegExp(
    r'^第[ \t　]*([零〇○一二两三四五六七八九十百千万0-9]+)[ \t　]*([章回节卷])',
  ).firstMatch(chapterOnly);
  if (chineseMatch != null) {
    final rawNumber = chineseMatch.group(1)!.replaceAll('○', '〇');
    final number = RegExp(r'^\d+$').hasMatch(rawNumber)
        ? int.tryParse(rawNumber)?.toString().padLeft(2, '0') ?? rawNumber
        : rawNumber;
    final unit = chineseMatch.group(2)!;
    final rest = chapterOnly
        .substring(chineseMatch.end)
        .replaceFirst(RegExp(r'^[ \t　:：·.\-—]+'), '')
        .trim();
    return rest.isEmpty ? '第$number$unit' : '第$number$unit $rest';
  }
  final englishMatch = RegExp(
    r'^Chapter[ \t]+(\d+|[IVXLCDM]+)(?=$|[ \t:.\-\]])',
    caseSensitive: false,
  ).firstMatch(chapterOnly);
  if (englishMatch != null) {
    final rawNumber = englishMatch.group(1)!;
    final number = RegExp(r'^\d+$').hasMatch(rawNumber)
        ? int.tryParse(rawNumber)?.toString().padLeft(2, '0') ?? rawNumber
        : rawNumber;
    final rest = chapterOnly
        .substring(englishMatch.end)
        .replaceFirst(RegExp(r'^[ \t:.\-]+'), '')
        .trim();
    return rest.isEmpty ? 'Chapter $number' : 'Chapter $number $rest';
  }
  return chapterOnly.replaceAll(RegExp(r'[ \t　]+'), ' ');
}

({int number, String unit})? parseChapterHeadingLabel(String rawTitle) {
  final parsed = _parseChapterHeading(rawTitle);
  if (parsed == null) return null;
  return (number: parsed.$1, unit: parsed.$2);
}

String chapterHeadingBody(String rawTitle) => _chapterTitleBody(rawTitle);

String _resolvedChapterLabel(ParsedChapter chapter, int index) {
  final explicit = chapter.chapterLabel.trim();
  if (explicit.isNotEmpty) return explicit;
  return _chapterLabelFor(chapter, index);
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
    final restText = rest < 10
        ? '零${digits[rest]}'
        : rest < 20
        ? '零一十${rest == 10 ? '' : digits[rest % 10]}'
        : rest < 100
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
  final catalogEntries = <({String text, String volume})>[];
  for (final outline in outlineTexts) {
    catalogEntries.addAll(_parseOutlineCatalogEntries(outline));
  }
  final structuredEntries = <String>[
    for (final outline in outlineTexts)
      ..._parseStructuredOutlineEntries(outline),
    for (final detail in detailedOutlineTexts)
      ..._parseStructuredOutlineEntries(detail),
  ];
  final catalogKeys = {for (final entry in catalogEntries) entry.text.trim()};
  final entries = <({String text, String volume})>[
    ...catalogEntries,
    for (final entry in structuredEntries)
      if (!catalogKeys.contains(entry.trim())) (text: entry, volume: ''),
  ];
  if (entries.isEmpty) {
    return List<String>.filled(chapters.length, '');
  }
  final remaining = List<int>.generate(entries.length, (i) => i);
  final resolved = List<String>.filled(chapters.length, '');
  final matchedChapter = List<bool>.filled(chapters.length, false);
  for (var i = 0; i < chapters.length; i++) {
    final chapter = chapters[i];
    final candidates = _outlineCandidatesForChapter(chapter, i);
    final chapterVolume = chapter.volumeTitle.trim();
    for (var j = 0; j < remaining.length; j++) {
      final entryIndex = remaining[j];
      final entry = entries[entryIndex];
      if (chapterVolume.isNotEmpty &&
          entry.volume.isNotEmpty &&
          entry.volume != chapterVolume) {
        continue;
      }
      final parsed = _matchOutlineEntryByHeading(entry.text, candidates);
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
      final chapterVolume = chapters[i].volumeTitle.trim();
      if (chapterVolume.isNotEmpty &&
          entry.volume.isNotEmpty &&
          entry.volume != chapterVolume) {
        continue;
      }
      final sep = _firstColonIndex(entry.text);
      if (sep != -1) {
        resolved[i] = entry.text.substring(sep + 1).trim();
      }
    }
  }
  return resolved;
}

List<String> _outlineCandidatesForChapter(ParsedChapter chapter, int index) {
  final title = chapter.title.trim();
  final label = chapter.chapterLabel.trim();
  final titleNumber = _chapterNumberFromTitle(title);
  final labelParsed = _parseChapterHeading(label);
  final number = titleNumber ?? labelParsed?.$1 ?? index + 1;
  final candidates = <String>{
    ..._outlineChapterHeadingCandidates(chapterNumber: number, rawTitle: title),
  };
  if (label.isNotEmpty) {
    final titleBody = _chapterTitleBody(title);
    candidates.add(label);
    final normalizedLabel = normalizeChapterLabel(label);
    if (normalizedLabel.isNotEmpty) candidates.add(normalizedLabel);
    if (labelParsed != null) {
      candidates.addAll(
        _outlineChapterHeadingCandidates(
          chapterNumber: labelParsed.$1,
          rawTitle: titleBody,
        ),
      );
    }
    for (final labelText in {label, normalizedLabel}) {
      if (labelText.isEmpty) continue;
      if (titleBody.isNotEmpty) {
        candidates.add('$labelText $titleBody');
        candidates.add('$labelText$titleBody');
      }
      if (title.isNotEmpty) {
        candidates.add('$labelText $title');
        candidates.add('$labelText$title');
      }
    }
  }
  return candidates.toList();
}

List<({String text, String volume})> _parseOutlineCatalogEntries(
  String outlineText,
) {
  final lines = outlineText.replaceAll('\r\n', '\n').split('\n');
  final entries = <({String text, String volume})>[];
  var inCatalog = false;
  var currentVolume = '';
  for (final rawLine in lines) {
    final trimmed = rawLine.trim();
    final headingMatch = RegExp(r'^(#{1,6})\s+(.+?)\s*$').firstMatch(trimmed);
    if (headingMatch != null) {
      final level = headingMatch.group(1)!.length;
      final heading = _cleanInlineMarkdown(headingMatch.group(2)!);
      if (inCatalog) {
        if (level >= 3) {
          currentVolume = heading;
          continue;
        }
        break;
      }
      inCatalog = heading == '章节目录';
      if (inCatalog) currentVolume = '';
      continue;
    }
    if (!inCatalog) continue;
    final bulletMatch = RegExp(r'^[-*]\s+(.*)$').firstMatch(trimmed);
    if (bulletMatch != null) {
      entries.add((text: bulletMatch.group(1)!.trim(), volume: currentVolume));
    } else if (trimmed.isNotEmpty && entries.isNotEmpty) {
      final last = entries.last;
      entries[entries.length - 1] = (
        text: '${last.text}\n$trimmed',
        volume: last.volume,
      );
    }
  }
  return entries;
}

final _outlineChapterEntryStart = RegExp(
  r'^(?:第\s*[零〇一二两三四五六七八九十百千万0-9]+\s*[章回节卷]|Chapter[ \t]+(?:\d+|[IVXLCDM]+)(?=$|[ \t:.\-\]]))',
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

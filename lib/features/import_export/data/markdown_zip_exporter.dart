import 'dart:convert';
import 'dart:io';

import 'zip_utf8_flags.dart';

import '../../../app/state/app_draft_store.dart';
import '../../../app/state/app_workspace_store.dart';
import '../../workbench/data/dialogue_speaker_store.dart';
import '../../workbench/data/quick_mark_store.dart';
import '../../workbench/data/sub_scene_store.dart';
import '../../workbench/domain/chapter_sub_scene_models.dart';
import '../../workbench/domain/dialogue_parser.dart';
import '../../workbench/domain/quick_mark_models.dart';
import '../../story_generation/domain/literary_quality_models.dart';
import '../../workbench/domain/review_anchor.dart';
import '../../workbench/domain/review_anchor_relocator.dart';
import 'external_document_importer.dart';
import 'import_export_progress.dart';
import 'standard_format_exporter.dart';

class MarkdownZipExportResult {
  const MarkdownZipExportResult({
    required this.zipPath,
    required this.bookTitle,
    required this.chapterCount,
    required this.characterCount,
    required this.worldNodeCount,
    required this.fileCount,
  });

  final String zipPath;
  final String bookTitle;
  final int chapterCount;
  final int characterCount;
  final int worldNodeCount;
  final int fileCount;
}

Future<MarkdownZipExportResult> exportProjectAsMarkdownZip({
  required AppWorkspaceStore workspaceStore,
  required AppDraftStore draftStore,
  required Directory outputDirectory,
  Set<String>? selectedSceneIds,
  QuickMarkStore? quickMarkStore,
  SubSceneStore? subSceneStore,
  DialogueSpeakerStore? dialogueSpeakerStore,
  ImportExportProgressCallback? onProgress,
}) async {
  final project = workspaceStore.currentProjectOrNull;
  if (project == null) {
    throw StateError('当前没有可导出的作品');
  }
  final allScenes = workspaceStore.scenes;
  final indexedScenes = <(int, SceneRecord)>[
    for (var i = 0; i < allScenes.length; i++)
      if (selectedSceneIds == null ||
          selectedSceneIds.contains(allScenes[i].id))
        (i + 1, allScenes[i]),
  ];
  if (selectedSceneIds != null && indexedScenes.isEmpty) {
    throw StateError('请至少选择一个要导出的章节');
  }
  final volumeDisplayNames = <String, String>{};
  for (final scene in allScenes) {
    final volume = scene.volumeTitle.trim();
    if (volume.isEmpty) continue;
    volumeDisplayNames.putIfAbsent(sceneVolumeKey(volume), () => volume);
  }
  String displayVolumeFor(SceneRecord scene) {
    final volume = scene.volumeTitle.trim();
    if (volume.isEmpty) return '';
    return volumeDisplayNames[sceneVolumeKey(volume)]!;
  }

  if (!outputDirectory.existsSync()) {
    outputDirectory.createSync(recursive: true);
  }

  final characters = workspaceStore.characters;
  final worldNodes = workspaceStore.worldNodes;
  final worldNodeRefsById = <String, ImportedWorldNodeRef>{};
  final worldNodeOccurrences = <String, int>{};
  for (final node in worldNodes) {
    final title = node.title.trim();
    final type = node.type.trim();
    final baseKey = '$title\u0000$type';
    final occurrence = worldNodeOccurrences[baseKey] ?? 0;
    worldNodeOccurrences[baseKey] = occurrence + 1;
    worldNodeRefsById[node.id] = ImportedWorldNodeRef(
      title: title,
      type: type,
      occurrence: occurrence,
    );
  }
  final detailedNodes = worldNodes.where((n) => n.type.trim() == '细纲').toList();
  final detailedGroupNodes = worldNodes
      .where((n) => n.type.trim() == '细纲分组')
      .toList();
  final settingNodes = worldNodes
      .where((n) => n.type.trim() != '细纲' && n.type.trim() != '细纲分组')
      .toList();
  final totalSteps =
      1 +
      characters.length +
      detailedNodes.length +
      settingNodes.length +
      indexedScenes.length +
      (quickMarkStore != null && indexedScenes.isNotEmpty
          ? indexedScenes.length
          : 0) +
      ((subSceneStore != null || dialogueSpeakerStore != null) &&
              indexedScenes.isNotEmpty
          ? indexedScenes.length
          : 0) +
      1;
  final reportEvery = totalSteps <= 50 ? 1 : (totalSteps / 50).ceil();
  var completedSteps = 0;
  var lastReportedStep = -1;
  Future<void> reportProgress(String message, {bool force = false}) async {
    if (onProgress == null) return;
    if (!force && completedSteps - lastReportedStep < reportEvery) {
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

  final safeTitle = _sanitizeFileName(project.title, fallback: '未命名作品');
  final stagingDir = Directory.systemTemp.createTempSync('n0vel_md_export_');
  try {
    final sourceDirectory = Directory('${stagingDir.path}/files');
    final relativePaths = <String>[];
    final structuredFiles = <Map<String, Object?>>[];
    final sceneOutlineStates = <ImportedSceneOutlineState>[];
    final rawBodiesBySceneId = <String, String>{};
    final manuscriptPathsBySceneId = <String, String>{};
    void writeEntry(String name, String content) {
      final path = './$safeTitle/$name';
      final file = File('${sourceDirectory.path}/$path');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
      relativePaths.add(path);
    }

    void declareStructuredFile(String name, String role, int entryLevel) {
      structuredFiles.add({
        'path': name,
        'role': role,
        'entryLevel': entryLevel,
      });
    }

    await reportProgress('正在整理导出资料…', force: true);
    final outlineBuf = StringBuffer()..writeln('# ${project.title}');
    if (project.genre.trim().isNotEmpty) {
      outlineBuf
        ..writeln()
        ..writeln('- 题材：${project.genre.trim()}');
    }
    final synopsis = indexedScenes.length < allScenes.length
        ? stripMarkdownZipChapterCatalog(project.summary)
        : project.summary.trim();
    if (synopsis.isNotEmpty) {
      outlineBuf
        ..writeln()
        ..writeln(synopsis);
    }
    if (indexedScenes.isNotEmpty) {
      outlineBuf
        ..writeln()
        ..writeln('## 章节目录')
        ..writeln();
      String formatOutlineEntry((int, SceneRecord) entry) {
        final (chapterNumber, scene) = entry;
        final displayTitle = _composeSceneHeading(scene, chapterNumber).heading;
        final summary = scene.summary.trim();
        return summary.isEmpty ? '- $displayTitle' : '- $displayTitle：$summary';
      }

      final hasVolumes = indexedScenes.any(
        (entry) => displayVolumeFor(entry.$2).isNotEmpty,
      );
      if (!hasVolumes) {
        for (final entry in indexedScenes) {
          outlineBuf.writeln(formatOutlineEntry(entry));
        }
      } else {
        final unscoped = <(int, SceneRecord)>[];
        final volumeOrder = <String>[];
        final byVolume = <String, List<(int, SceneRecord)>>{};
        for (final entry in indexedScenes) {
          final volume = displayVolumeFor(entry.$2);
          if (volume.isEmpty) {
            unscoped.add(entry);
          } else {
            byVolume
                .putIfAbsent(volume, () {
                  volumeOrder.add(volume);
                  return <(int, SceneRecord)>[];
                })
                .add(entry);
          }
        }
        for (final entry in unscoped) {
          outlineBuf.writeln(formatOutlineEntry(entry));
        }
        if (unscoped.isNotEmpty) outlineBuf.writeln();
        for (var i = 0; i < volumeOrder.length; i++) {
          final volume = volumeOrder[i];
          outlineBuf
            ..writeln('### $volume')
            ..writeln();
          for (final entry in byVolume[volume]!) {
            outlineBuf.writeln(formatOutlineEntry(entry));
          }
          if (i < volumeOrder.length - 1) outlineBuf.writeln();
        }
      }
    }
    writeEntry('大纲.md', '${outlineBuf.toString().trim()}\n');
    completedSteps++;

    if (characters.isNotEmpty) {
      await reportProgress('正在导出人物设定（共 ${characters.length} 位）…', force: true);
      final charBuf = StringBuffer()..writeln('# 人物设定');
      var processedCharacters = 0;
      for (final c in characters) {
        _writeStructuredEntry(
          charBuf,
          heading: c.name,
          summary: c.summary,
          fields: [
            ('定位', c.role),
            ('核心需求', c.need),
            ('备注', c.note),
            ('引用摘要', c.referenceSummary),
          ],
        );
        processedCharacters++;
        completedSteps++;
        await reportProgress(
          '正在导出人物设定（$processedCharacters/${characters.length} 位）…',
        );
      }
      writeEntry('人物设定.md', '${charBuf.toString().trim()}\n');
      declareStructuredFile('人物设定.md', 'characterSetting', 3);
    }

    if (detailedNodes.isNotEmpty || detailedGroupNodes.isNotEmpty) {
      await reportProgress('正在导出细纲（共 ${detailedNodes.length} 条）…', force: true);
      final detailedExport = _buildDetailedOutlineMarkdown(
        detailedNodes,
        detailedGroupNodes,
      );
      writeEntry('细纲.md', '${detailedExport.markdown}\n');
      declareStructuredFile(
        '细纲.md',
        'detailedOutline',
        detailedExport.entryLevel,
      );
      completedSteps += detailedNodes.length;
      await reportProgress(
        '正在导出细纲（${detailedNodes.length}/${detailedNodes.length} 条）…',
      );
    }

    if (settingNodes.isNotEmpty) {
      await reportProgress(
        '正在导出设定资料（共 ${settingNodes.length} 条）…',
        force: true,
      );
      final buf = StringBuffer()..writeln('# 设定资料');
      var processedNodes = 0;
      for (final node in settingNodes) {
        _writeStructuredEntry(
          buf,
          heading: node.title,
          summary: node.summary,
          fields: [
            ('分类', node.type),
            ('地点', node.location),
            ('规则摘要', node.ruleSummary),
            ('详情', node.detail),
            ('引用摘要', node.referenceSummary),
          ],
        );
        processedNodes++;
        completedSteps++;
        await reportProgress(
          '正在导出设定资料（$processedNodes/${settingNodes.length} 条）…',
        );
      }
      writeEntry('设定资料.md', '${buf.toString().trim()}\n');
      declareStructuredFile('设定资料.md', 'worldSetting', 3);
    }

    if (indexedScenes.isNotEmpty) {
      await reportProgress(
        '正在读取并写入正文（共 ${indexedScenes.length} 章）…',
        force: true,
      );
      final usedFileNamesByVolume = <String, Set<String>>{};
      final volumeFolders = <String, String>{};
      final usedVolumeFolders = <String>{};
      String volumeFolderFor(String volume) {
        final existing = volumeFolders[volume];
        if (existing != null) return existing;
        final base = _cleanPathComponent(volume);
        var candidate = base;
        var suffix = 2;
        while (!usedVolumeFolders.add(candidate)) {
          candidate = '${base}_$suffix';
          suffix++;
        }
        volumeFolders[volume] = candidate;
        return candidate;
      }

      for (var i = 0; i < indexedScenes.length; i++) {
        final (chapterNumber, scene) = indexedScenes[i];
        final volume = displayVolumeFor(scene);
        final rawBody = await draftStore.readTextForScope(
          '${project.id}::${scene.id}',
        );
        rawBodiesBySceneId[scene.id] = rawBody;
        final usedFileNames = usedFileNamesByVolume.putIfAbsent(
          volume,
          () => <String>{},
        );
        final composed = _composeSceneHeading(scene, chapterNumber);
        final chapterFileName = _buildChapterFileName(
          composed.fileStem,
          usedFileNames,
        );
        final relativePath = volume.isEmpty
            ? '正文/$chapterFileName'
            : '正文/${volumeFolderFor(volume)}/$chapterFileName';
        manuscriptPathsBySceneId[scene.id] = relativePath;
        writeEntry(relativePath, '# ${composed.heading}\n\n$rawBody');
        final sceneTitle = scene.title.trim();
        final chapterLabel = scene.chapterLabel.trim();
        structuredFiles.add({
          'path': relativePath,
          'role': 'manuscript',
          'entryLevel': 1,
          'order': chapterNumber,
          'volume': volume,
          'chapterLabel': chapterLabel,
          'title': sceneTitle,
        });
        final pinnedNodeId = workspaceStore.pinnedOutlineNodeIdForScene(
          scene.id,
        );
        sceneOutlineStates.add(
          ImportedSceneOutlineState(
            sceneTitle: sceneTitle,
            chapterLabel: chapterLabel,
            volumeTitle: volume,
            manuscriptPath: relativePath,
            pinnedOutlineNode: pinnedNodeId == null
                ? null
                : worldNodeRefsById[pinnedNodeId],
            linkedWorldNodes: [
              for (final node in worldNodes)
                if (node.linkedSceneIds.contains(scene.id))
                  worldNodeRefsById[node.id]!,
            ],
          ),
        );
        completedSteps++;
        await reportProgress('正在读取并写入正文（${i + 1}/${indexedScenes.length} 章）…');
      }
    }

    if (quickMarkStore != null && indexedScenes.isNotEmpty) {
      await reportProgress(
        '正在导出批改标注（共 ${indexedScenes.length} 章）…',
        force: true,
      );
      final annotationScenes = <ImportedSceneAnnotations>[];
      for (var i = 0; i < indexedScenes.length; i++) {
        final (_, scene) = indexedScenes[i];
        final annotations = quickMarkStore.annotationsForScene(
          '${project.id}::${scene.id}',
        );
        if (annotations.isNotEmpty) {
          final rawBody = rawBodiesBySceneId[scene.id]!;
          annotationScenes.add(
            ImportedSceneAnnotations(
              sceneTitle: scene.title,
              chapterLabel: scene.chapterLabel,
              volumeTitle: displayVolumeFor(scene),
              manuscriptPath: manuscriptPathsBySceneId[scene.id]!,
              annotations: [
                for (final annotation in annotations)
                  () {
                    final resolved = _resolveExportAnnotationSpan(
                      annotation,
                      rawBody,
                    );
                    return ImportedAnnotationRecord(
                      category: annotation.category.name,
                      note: annotation.note,
                      status: annotation.status.name,
                      quotedText: resolved.quotedText,
                      startOffset: resolved.start,
                      endOffset: resolved.end,
                      offsetReliable: resolved.offsetReliable,
                      resolvedQuotedText: resolved.resolvedQuotedText,
                      resolvedStartOffset: resolved.resolvedStartOffset,
                      resolvedEndOffset: resolved.resolvedEndOffset,
                      createdAtMs: annotation.createdAtMs,
                      updatedAtMs: annotation.updatedAtMs,
                    );
                  }(),
              ],
            ),
          );
        }
        completedSteps++;
        await reportProgress('正在导出批改标注（${i + 1}/${indexedScenes.length} 章）…');
      }
      if (annotationScenes.isNotEmpty) {
        writeEntry(
          '批注.json',
          '${const JsonEncoder.withIndent('  ').convert({
            'schemaVersion': 1,
            'scenes': [for (final scene in annotationScenes) scene.toJson()],
          })}\n',
        );
      }
    }

    if ((subSceneStore != null || dialogueSpeakerStore != null) &&
        indexedScenes.isNotEmpty) {
      await reportProgress(
        '正在导出分场、审阅记录与对白分类（共 ${indexedScenes.length} 章）…',
        force: true,
      );
      final workbenchScenes = <ImportedSceneWorkbenchData>[];
      for (var i = 0; i < indexedScenes.length; i++) {
        final (_, scene) = indexedScenes[i];
        final sceneScopeId = '${project.id}::${scene.id}';
        final subScenes = subSceneStore == null
            ? const <ChapterSubScene>[]
            : subSceneStore.subScenesForScope(sceneScopeId);
        final reviews = subSceneStore == null
            ? const <SubSceneReviewEntry>[]
            : subSceneStore.reviewsForScope(sceneScopeId);
        final dialogueOverrides = dialogueSpeakerStore == null
            ? const <DialogueSpeakerOverride>[]
            : dialogueSpeakerStore.overridesForScope(sceneScopeId);
        if (subScenes.isEmpty && dialogueOverrides.isEmpty) {
          completedSteps++;
          await reportProgress(
            '正在导出分场、审阅记录与对白分类（${i + 1}/${indexedScenes.length} 章）…',
          );
          continue;
        }
        final reviewsBySubScene = <String, List<SubSceneReviewEntry>>{};
        for (final review in reviews) {
          reviewsBySubScene
              .putIfAbsent(review.subSceneId, () => <SubSceneReviewEntry>[])
              .add(review);
        }
        workbenchScenes.add(
          ImportedSceneWorkbenchData(
            sceneTitle: scene.title,
            chapterLabel: scene.chapterLabel,
            volumeTitle: displayVolumeFor(scene),
            manuscriptPath: manuscriptPathsBySceneId[scene.id]!,
            subScenes: [
              for (final subScene in subScenes)
                ImportedSubSceneRecord(
                  title: subScene.title,
                  quotedText: subScene.anchor.quotedText,
                  startOffset:
                      subScene.anchor.effectiveStart ??
                      subScene.anchor.startOffset,
                  endOffset:
                      subScene.anchor.effectiveEnd ?? subScene.anchor.endOffset,
                  createdAtMs: subScene.createdAtMs,
                  updatedAtMs: subScene.updatedAtMs,
                  reviews: [
                    for (final review
                        in reviewsBySubScene[subScene.id] ?? const [])
                      ImportedSubSceneReviewRecord(
                        category: _subSceneReviewCategoryWire(review.category),
                        reviewer: review.reviewer,
                        content: review.content,
                        createdAtMs: review.createdAtMs,
                        updatedAtMs: review.updatedAtMs,
                      ),
                  ],
                ),
            ],
            dialogueOverrides: [
              for (final override in dialogueOverrides)
                ImportedDialogueOverrideRecord(
                  classification: _dialogueClassificationWire(
                    override.classification,
                  ),
                  speakerName: override.speakerName,
                  quotedText: override.anchor.quotedText,
                  startOffset:
                      override.anchor.effectiveStart ??
                      override.anchor.startOffset,
                  endOffset:
                      override.anchor.effectiveEnd ?? override.anchor.endOffset,
                  updatedAtMs: override.updatedAtMs,
                ),
            ],
          ),
        );
        completedSteps++;
        await reportProgress(
          '正在导出分场、审阅记录与对白分类（${i + 1}/${indexedScenes.length} 章）…',
        );
      }
      if (workbenchScenes.isNotEmpty) {
        writeEntry(
          '工作台记录.json',
          '${const JsonEncoder.withIndent('  ').convert({
            'schemaVersion': 1,
            'scenes': [for (final scene in workbenchScenes) scene.toJson()],
          })}\n',
        );
      }
    }

    if (structuredFiles.isNotEmpty) {
      writeEntry(
        '作品结构.json',
        '${const JsonEncoder.withIndent('  ').convert({
          'schemaVersion': 1,
          'files': structuredFiles,
          'sceneStates': [for (final state in sceneOutlineStates) state.toJson()],
        })}\n',
      );
    }

    await reportProgress('正在生成压缩包…', force: true);
    final outputZip = File(
      '${outputDirectory.path}/$safeTitle-导出.zip',
    ).absolute;
    if (outputZip.existsSync()) {
      outputZip.deleteSync();
    }
    final zipResult = _createZipArchiveSync(
      sourceDirectory: sourceDirectory,
      relativePaths: relativePaths,
      outputZipPath: outputZip.path,
    );
    if (zipResult.exitCode != 0 || !outputZip.existsSync()) {
      throw StateError('生成压缩包失败：${zipResult.stderr}');
    }
    ensureZipUtf8FilenameFlags(outputZip);
    completedSteps++;

    return MarkdownZipExportResult(
      zipPath: outputZip.path,
      bookTitle: project.title,
      chapterCount: indexedScenes.length,
      characterCount: characters.length,
      worldNodeCount: detailedNodes.length + settingNodes.length,
      fileCount: relativePaths.length,
    );
  } finally {
    if (stagingDir.existsSync()) {
      stagingDir.deleteSync(recursive: true);
    }
  }
}

Future<File> exportProjectAsSingleFile({
  required AppWorkspaceStore workspaceStore,
  required AppDraftStore draftStore,
  required Directory outputDirectory,
  required StandardExportFormat format,
  required StandardExportMode mode,
  Set<String>? selectedSceneIds,
  ImportExportProgressCallback? onProgress,
}) async {
  final project = workspaceStore.currentProjectOrNull;
  if (project == null) {
    throw StateError('当前没有可导出的作品');
  }
  final allScenes = workspaceStore.scenes;
  final scenes = selectedSceneIds == null
      ? allScenes
      : allScenes
            .where((scene) => selectedSceneIds.contains(scene.id))
            .toList();
  if (selectedSceneIds != null && scenes.isEmpty) {
    throw StateError('请至少选择一个要导出的章节');
  }
  if (!outputDirectory.existsSync()) {
    outputDirectory.createSync(recursive: true);
  }

  final totalSteps = scenes.length + 1;
  final reportEvery = totalSteps <= 50 ? 1 : (totalSteps / 50).ceil();
  var completedSteps = 0;
  var lastReportedStep = -1;
  Future<void> reportProgress(String message, {bool force = false}) async {
    if (onProgress == null) return;
    if (!force && completedSteps - lastReportedStep < reportEvery) {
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

  await reportProgress('正在读取正文（共 ${scenes.length} 章）…', force: true);
  final characters = workspaceStore.characters;
  final worldNodes = workspaceStore.worldNodes;
  final sceneTexts = <String>[];
  for (var i = 0; i < scenes.length; i++) {
    final scene = scenes[i];
    final text = await draftStore.readTextForScope(
      '${project.id}::${scene.id}',
    );
    final trimmed = text.trim();
    if (trimmed.isNotEmpty) {
      sceneTexts.add('${standardSceneHeading(scene)}\n\n$trimmed');
    }
    completedSteps++;
    await reportProgress('正在读取正文（${i + 1}/${scenes.length} 章）…');
  }

  await reportProgress('正在生成导出文件…', force: true);
  final input = StandardExportInput(
    project: project,
    characters: characters,
    worldNodes: worldNodes,
    scenes: scenes,
    draftText: sceneTexts.join('\n\n---\n\n'),
    mode: mode,
  );
  final exported = StandardFormatExporter().export(input, format, mode: mode);
  final safeTitle = _sanitizeFileName(project.title, fallback: '未命名作品');
  final ext = switch (format) {
    StandardExportFormat.markdown => 'md',
    StandardExportFormat.plainText => 'txt',
    StandardExportFormat.html => 'html',
    StandardExportFormat.json => 'json',
  };
  final String outputStem;
  if (selectedSceneIds != null && scenes.length == 1) {
    final safeChapter = _sanitizeFileName(scenes.single.title, fallback: '章节');
    outputStem = '${safeTitle}_$safeChapter';
  } else if (selectedSceneIds != null && scenes.length < allScenes.length) {
    outputStem = '${safeTitle}_选定${scenes.length}章';
  } else {
    outputStem = safeTitle;
  }
  final outputFile = File('${outputDirectory.path}/$outputStem.$ext').absolute;
  outputFile.writeAsStringSync(exported);
  completedSteps++;
  return outputFile;
}

String _subSceneReviewCategoryWire(SubSceneReviewCategory category) {
  return switch (category) {
    SubSceneReviewCategory.sentenceChinese => 'sentenceChinese',
    SubSceneReviewCategory.dialogue => 'dialogue',
    SubSceneReviewCategory.action => 'action',
    SubSceneReviewCategory.firstReading => 'firstReading',
    SubSceneReviewCategory.modelOpinion => 'modelOpinion',
  };
}

String _dialogueClassificationWire(DialogueClassification classification) {
  return switch (classification) {
    DialogueClassification.spoken => 'spoken',
    DialogueClassification.monologue => 'monologue',
    DialogueClassification.written => 'written',
    DialogueClassification.quoteOrTerm => 'quoteOrTerm',
    DialogueClassification.excluded => 'excluded',
  };
}

({String markdown, int entryLevel}) _buildDetailedOutlineMarkdown(
  List<WorldNodeRecord> detailedNodes,
  List<WorldNodeRecord> groupNodes,
) {
  List<String> groupSegments(String? rawPath) {
    if (rawPath == null) return const [];
    return rawPath
        .split(RegExp(r'\s*/\s*'))
        .map((segment) => segment.trim())
        .where((segment) => segment.isNotEmpty)
        .toList();
  }

  final groupNotes = <String, String>{};
  final groupPaths = <String>{};
  void recordGroup(String rawTitle, String? rawNote) {
    final path = groupSegments(rawTitle).join(' / ');
    if (path.isEmpty) return;
    groupPaths.add(path);
    final note = (rawNote ?? '').replaceAll('\r\n', '\n').trim();
    if (note.isEmpty) return;
    final segments = {
      for (final part in groupNotes[path]?.split('\n\n') ?? const <String>[])
        if (part.trim().isNotEmpty) part.trim(),
      for (final part in note.split('\n\n'))
        if (part.trim().isNotEmpty) part.trim(),
    };
    groupNotes[path] = segments.join('\n\n');
  }

  var maxDepth = 0;
  for (final node in groupNodes) {
    recordGroup(node.title, node.summary);
    final depth = groupSegments(node.title).length;
    if (depth > maxDepth) maxDepth = depth;
  }
  final entries = <({WorldNodeRecord node, String? groupPath, String body})>[];
  for (final node in detailedNodes) {
    final split = _splitDetailedOutlineSummary(node.summary);
    if (split.groupPath != null) {
      recordGroup(split.groupPath!, split.groupNote);
    }
    if (split.groupPath != null) {
      final depth = groupSegments(split.groupPath).length;
      if (depth > maxDepth) maxDepth = depth;
    }
    entries.add((node: node, groupPath: split.groupPath, body: split.body));
  }
  final chapterLevel = (2 + maxDepth).clamp(3, 6);
  final buf = StringBuffer()..writeln('# 细纲');
  var currentPath = <String>[];
  final writtenNotePaths = <String>{};

  void writeGroupPath(List<String> segments) {
    var common = 0;
    while (common < currentPath.length &&
        common < segments.length &&
        currentPath[common] == segments[common]) {
      common++;
    }
    currentPath = currentPath.sublist(0, common);
    for (var i = common; i < segments.length; i++) {
      currentPath.add(segments[i]);
      final fullPath = currentPath.join(' / ');
      final level = (2 + i).clamp(2, chapterLevel - 1);
      buf
        ..writeln()
        ..writeln('${'#' * level} ${segments[i]}');
      if (writtenNotePaths.add(fullPath)) {
        final note = groupNotes[fullPath]?.trim() ?? '';
        if (note.isNotEmpty) {
          buf
            ..writeln()
            ..writeln(note);
        }
      }
    }
  }

  for (final entry in entries) {
    writeGroupPath(groupSegments(entry.groupPath));
    _writeStructuredEntry(
      buf,
      heading: entry.node.title,
      summary: entry.body,
      headingLevel: chapterLevel,
      fields: [
        ('分类', entry.node.type),
        ('地点', entry.node.location),
        ('规则摘要', entry.node.ruleSummary),
        ('详情', entry.node.detail),
        ('引用摘要', entry.node.referenceSummary),
      ],
    );
  }
  for (final path in groupPaths) {
    if (writtenNotePaths.contains(path)) continue;
    writeGroupPath(groupSegments(path));
  }
  return (markdown: buf.toString().trim(), entryLevel: chapterLevel);
}

({String body, String? groupPath, String? groupNote})
_splitDetailedOutlineSummary(String raw) {
  final normalized = raw.replaceAll('\r\n', '\n');
  final lines = normalized.split('\n');
  String? groupPath;
  String? groupNote;
  final bodyLines = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final trimmed = lines[i].trim();
    if (trimmed.startsWith('- 分组：')) {
      final value = trimmed.substring('- 分组：'.length).trim();
      if (groupPath == null && value.isNotEmpty) {
        groupPath = value;
      }
      continue;
    }
    if (trimmed.startsWith('- 分组说明：')) {
      final first = trimmed.substring('- 分组说明：'.length).trim();
      final note = [first, ...lines.sublist(i + 1)].join('\n').trim();
      if (note.isNotEmpty) groupNote = note;
      break;
    }
    bodyLines.add(lines[i]);
  }
  if (groupPath == null) {
    return (
      body: bodyLines.join('\n').trim(),
      groupPath: null,
      groupNote: null,
    );
  }
  return (
    body: bodyLines.join('\n').trim(),
    groupPath: groupPath,
    groupNote: groupNote,
  );
}

void _writeStructuredEntry(
  StringBuffer buf, {
  required String heading,
  required String summary,
  required List<(String, String)> fields,
  int headingLevel = 3,
}) {
  final level = headingLevel.clamp(1, 6);
  buf
    ..writeln()
    ..writeln('${'#' * level} $heading');
  final singleLineFields = <(String, String)>[];
  final multiLineFields = <(String, String)>[];
  for (final (label, rawValue) in fields) {
    final normalized = rawValue.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) continue;
    if (normalized.contains('\n')) {
      multiLineFields.add((label, normalized));
    } else {
      singleLineFields.add((label, normalized));
    }
  }
  if (singleLineFields.isNotEmpty) {
    buf.writeln();
    for (final (label, value) in singleLineFields) {
      buf.writeln('- $label：$value');
    }
  }
  final normalizedSummary = summary.replaceAll('\r\n', '\n').trim();
  if (normalizedSummary.isNotEmpty) {
    buf
      ..writeln()
      ..writeln(normalizedSummary);
  }
  final fieldHeadingLevel = (level + 1).clamp(1, 6);
  for (final (label, value) in multiLineFields) {
    buf
      ..writeln()
      ..writeln('${'#' * fieldHeadingLevel} $label')
      ..writeln()
      ..writeln(value);
  }
}

({String heading, String fileStem}) _composeSceneHeading(
  SceneRecord scene,
  int fallbackNumber,
) {
  final rawLabel = scene.chapterLabel.trim();
  final normalizedLabel = normalizeChapterLabel(rawLabel);
  final label = normalizedLabel.isEmpty
      ? '第${fallbackNumber.toString().padLeft(2, '0')}章'
      : normalizedLabel;
  final safeLabel = _cleanPathComponent(label);
  final title = scene.title.trim();
  if (title.isEmpty) {
    return (heading: label, fileStem: safeLabel);
  }
  final titleParsed = parseChapterHeadingLabel(title);
  final labelParsed = parseChapterHeadingLabel(label);
  if (titleParsed != null &&
      labelParsed != null &&
      titleParsed.number == labelParsed.number &&
      titleParsed.unit == labelParsed.unit) {
    return (heading: title, fileStem: _cleanPathComponent(title));
  }
  final titleBody = titleParsed == null ? title : chapterHeadingBody(title);
  if (titleBody.isEmpty) {
    return (heading: label, fileStem: safeLabel);
  }
  return (
    heading: '$label $titleBody',
    fileStem: '${safeLabel}_${_cleanPathComponent(titleBody)}',
  );
}

String _buildChapterFileName(String baseName, Set<String> usedNames) {
  if (usedNames.add(baseName)) {
    return '$baseName.md';
  }
  var suffix = 2;
  while (!usedNames.add('${baseName}_$suffix')) {
    suffix++;
  }
  return '${baseName}_$suffix.md';
}

({
  int start,
  int end,
  String quotedText,
  bool offsetReliable,
  String? resolvedQuotedText,
  int? resolvedStartOffset,
  int? resolvedEndOffset,
})
_resolveExportAnnotationSpan(QuickMarkAnnotation annotation, String rawBody) {
  final anchor = annotation.anchor;
  final oldQuote = anchor.quotedText;
  final rawHash = ReviewAnchor.hashDocument(rawBody);
  bool spanMatches(ReviewAnchor candidate, TextEvidenceSpan? span) =>
      span != null &&
      span.startOffset >= 0 &&
      span.endOffset <= rawBody.length &&
      span.startOffset < span.endOffset &&
      rawBody.substring(span.startOffset, span.endOffset) == span.localExcerpt;
  bool trustStoredSpan(ReviewAnchor candidate, TextEvidenceSpan? span) =>
      (candidate.matchState == AnchorMatchState.reanchored ||
          candidate.sourceVersionHash == rawHash) &&
      spanMatches(candidate, span);

  var effective = anchor;
  var span = anchor.toTextEvidenceSpan();
  if (!trustStoredSpan(anchor, span)) {
    final skipRelocation =
        annotation.status == QuickMarkStatus.resolved &&
        anchor.matchState == AnchorMatchState.needsRelocation &&
        anchor.finalQuotedText == null;
    if (!skipRelocation) {
      effective = const ReviewAnchorRelocator()
          .relocate(anchor, currentText: rawBody, currentHash: rawHash)
          .anchor;
    }
    span = effective.toTextEvidenceSpan();
    if (!spanMatches(effective, span)) {
      effective = effective.copyWith(
        matchState: AnchorMatchState.needsRelocation,
        lastResolvedStart: null,
        lastResolvedEnd: null,
        resolvedQuotedText: null,
      );
      span = null;
    }
  }

  if (span != null && span.localExcerpt == oldQuote) {
    final finalText = anchor.finalQuotedText;
    final hasFinal = finalText != null && finalText != oldQuote;
    return (
      start: span.startOffset,
      end: span.endOffset,
      quotedText: oldQuote,
      offsetReliable: true,
      resolvedQuotedText: hasFinal ? finalText : null,
      resolvedStartOffset: null,
      resolvedEndOffset: null,
    );
  }

  if (span != null) {
    final resolvedText = anchor.finalQuotedText ?? span.localExcerpt;
    if (resolvedText != oldQuote) {
      return (
        start: anchor.startOffset,
        end: anchor.endOffset,
        quotedText: oldQuote,
        offsetReliable: false,
        resolvedQuotedText: resolvedText,
        resolvedStartOffset: span.startOffset,
        resolvedEndOffset: span.endOffset,
      );
    }
  }

  final finalText = anchor.finalQuotedText;
  final hasFinal = finalText != null && finalText != oldQuote;
  return (
    start: anchor.startOffset,
    end: anchor.endOffset,
    quotedText: oldQuote,
    offsetReliable: false,
    resolvedQuotedText: hasFinal ? finalText : null,
    resolvedStartOffset: null,
    resolvedEndOffset: null,
  );
}

String _cleanPathComponent(String raw) {
  return raw
      .trim()
      .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
      .replaceAll(RegExp(r'\s+'), ' ');
}

String _sanitizeFileName(String raw, {required String fallback}) {
  final cleaned = _cleanPathComponent(raw);
  return cleaned.isEmpty ? fallback : cleaned;
}

ProcessResult _createZipArchiveSync({
  required Directory sourceDirectory,
  required List<String> relativePaths,
  required String outputZipPath,
}) {
  final stagingPath = sourceDirectory.parent.path;
  if (Platform.isWindows) {
    final manifest = File('$stagingPath/entries.json')
      ..writeAsStringSync(jsonEncode(relativePaths));
    const command =
        r"$ErrorActionPreference = 'Stop'; "
        r'Add-Type -AssemblyName System.IO.Compression; '
        r'Add-Type -AssemblyName System.IO.Compression.FileSystem; '
        r'$entries = Get-Content -LiteralPath $env:N0VEL_ZIP_ENTRIES -Encoding UTF8 -Raw | ConvertFrom-Json; '
        r'$archive = [System.IO.Compression.ZipFile]::Open($env:N0VEL_ZIP_DST, '
        r'[System.IO.Compression.ZipArchiveMode]::Create, [System.Text.Encoding]::UTF8); '
        r'try { foreach ($entry in $entries) { '
        r'$source = Join-Path $env:N0VEL_ZIP_SRC $entry; '
        r'[void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile('
        r'$archive, $source, $entry.Substring(2), [System.IO.Compression.CompressionLevel]::Optimal) '
        r'} } finally { $archive.Dispose() }';
    return Process.runSync(
      'powershell',
      ['-NoProfile', '-Command', command],
      environment: {
        'N0VEL_ZIP_SRC': sourceDirectory.path,
        'N0VEL_ZIP_DST': outputZipPath,
        'N0VEL_ZIP_ENTRIES': manifest.path,
      },
    );
  }
  final manifest = File('$stagingPath/entries.txt')
    ..writeAsStringSync('${relativePaths.join('\n')}\n');
  return Process.runSync('/bin/sh', [
    '-c',
    r'exec /usr/bin/zip -q -@ "$1" < "$2"',
    'zip',
    outputZipPath,
    manifest.path,
  ], workingDirectory: sourceDirectory.path);
}

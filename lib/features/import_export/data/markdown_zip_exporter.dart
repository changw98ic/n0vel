import 'dart:io';

import 'zip_utf8_flags.dart';

import '../../../app/state/app_draft_store.dart';
import '../../../app/state/app_workspace_store.dart';
import 'standard_format_exporter.dart';

final _existingChapterPrefixPattern = RegExp(
  r'^(?:第[一二三四五六七八九十百千万零〇0-9]+[章回节卷]|Chapter\s+\d+)',
  caseSensitive: false,
);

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
}) async {
  final project = workspaceStore.currentProjectOrNull;
  if (project == null) {
    throw StateError('当前没有可导出的作品');
  }
  final allScenes = workspaceStore.scenes;
  final indexedScenes = <(int, SceneRecord)>[
    for (var i = 0; i < allScenes.length; i++)
      if (selectedSceneIds == null || selectedSceneIds.contains(allScenes[i].id))
        (i + 1, allScenes[i]),
  ];
  if (selectedSceneIds != null && indexedScenes.isEmpty) {
    throw StateError('请至少选择一个要导出的章节');
  }
  if (!outputDirectory.existsSync()) {
    outputDirectory.createSync(recursive: true);
  }

  final safeTitle = _sanitizeFileName(project.title, fallback: '未命名作品');
  final stagingDir = Directory.systemTemp.createTempSync('n0vel_md_export_');
  try {
    final rootDir = Directory('${stagingDir.path}/$safeTitle')
      ..createSync(recursive: true);
    var fileCount = 0;

    final outlineBuf = StringBuffer()..writeln('# ${project.title}');
    if (project.genre.trim().isNotEmpty) {
      outlineBuf
        ..writeln()
        ..writeln('- 题材：${project.genre.trim()}');
    }
    if (project.summary.trim().isNotEmpty) {
      outlineBuf
        ..writeln()
        ..writeln(project.summary.trim());
    }
    if (indexedScenes.isNotEmpty) {
      outlineBuf
        ..writeln()
        ..writeln('## 章节目录')
        ..writeln();
      for (final (chapterNumber, scene) in indexedScenes) {
        final displayTitle = _formatChapterHeading(chapterNumber, scene.title);
        final summary = scene.summary.trim();
        outlineBuf.writeln(
          summary.isEmpty ? '- $displayTitle' : '- $displayTitle：$summary',
        );
      }
    }
    File(
      '${rootDir.path}/大纲.md',
    ).writeAsStringSync('${outlineBuf.toString().trim()}\n');
    fileCount++;

    final characters = workspaceStore.characters;
    if (characters.isNotEmpty) {
      final charBuf = StringBuffer()..writeln('# 人物设定');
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
      }
      File(
        '${rootDir.path}/人物设定.md',
      ).writeAsStringSync('${charBuf.toString().trim()}\n');
      fileCount++;
    }

    final detailedNodes = workspaceStore.worldNodes
        .where((n) => n.type.trim() == '细纲')
        .toList();
    final settingNodes = workspaceStore.worldNodes
        .where((n) => n.type.trim() != '细纲')
        .toList();

    if (detailedNodes.isNotEmpty) {
      final buf = StringBuffer()..writeln('# 细纲');
      for (final node in detailedNodes) {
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
      }
      File(
        '${rootDir.path}/细纲.md',
      ).writeAsStringSync('${buf.toString().trim()}\n');
      fileCount++;
    }

    if (settingNodes.isNotEmpty) {
      final buf = StringBuffer()..writeln('# 设定资料');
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
      }
      File(
        '${rootDir.path}/设定资料.md',
      ).writeAsStringSync('${buf.toString().trim()}\n');
      fileCount++;
    }

    if (indexedScenes.isNotEmpty) {
      final chaptersDir = Directory('${rootDir.path}/正文')
        ..createSync(recursive: true);
      final usedFileNames = <String>{};
      for (final (chapterNumber, scene) in indexedScenes) {
        final rawBody = await draftStore.readTextForScope(
          '${project.id}::${scene.id}',
        );
        final formattedBody = _formatMarkdownBody(rawBody);
        final chapterFileName = _buildChapterFileName(
          chapterNumber,
          scene.title,
          usedFileNames,
        );
        final chapterFile = File('${chaptersDir.path}/$chapterFileName');
        final content = formattedBody.isEmpty
            ? '# ${scene.title}\n'
            : '# ${scene.title}\n\n$formattedBody\n';
        chapterFile.writeAsStringSync(content);
        fileCount++;
      }
    }

    final outputZip = File(
      '${outputDirectory.path}/$safeTitle-导出.zip',
    ).absolute;
    if (outputZip.existsSync()) {
      outputZip.deleteSync();
    }
    final zipResult = _createZipArchiveSync(
      stagingDir: stagingDir.path,
      sourceFolderName: safeTitle,
      sourceFolderPath: rootDir.path,
      outputZipPath: outputZip.path,
    );
    if (zipResult.exitCode != 0 || !outputZip.existsSync()) {
      throw StateError('生成压缩包失败：${zipResult.stderr}');
    }
    ensureZipUtf8FilenameFlags(outputZip);

    return MarkdownZipExportResult(
      zipPath: outputZip.path,
      bookTitle: project.title,
      chapterCount: indexedScenes.length,
      characterCount: characters.length,
      worldNodeCount: detailedNodes.length + settingNodes.length,
      fileCount: fileCount,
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
}) async {
  final project = workspaceStore.currentProjectOrNull;
  if (project == null) {
    throw StateError('当前没有可导出的作品');
  }
  final allScenes = workspaceStore.scenes;
  final scenes = selectedSceneIds == null
      ? allScenes
      : allScenes.where((scene) => selectedSceneIds.contains(scene.id)).toList();
  if (selectedSceneIds != null && scenes.isEmpty) {
    throw StateError('请至少选择一个要导出的章节');
  }
  if (!outputDirectory.existsSync()) {
    outputDirectory.createSync(recursive: true);
  }

  final characters = workspaceStore.characters;
  final worldNodes = workspaceStore.worldNodes;
  final sceneTexts = <String>[];
  for (final scene in scenes) {
    final text = await draftStore.readTextForScope(
      '${project.id}::${scene.id}',
    );
    final trimmed = text.trim();
    if (trimmed.isNotEmpty) {
      sceneTexts.add('${scene.title}\n\n$trimmed');
    }
  }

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
  return outputFile;
}

void _writeStructuredEntry(
  StringBuffer buf, {
  required String heading,
  required String summary,
  required List<(String, String)> fields,
}) {
  buf
    ..writeln()
    ..writeln('### $heading');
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
  for (final (label, value) in multiLineFields) {
    buf
      ..writeln()
      ..writeln('#### $label')
      ..writeln()
      ..writeln(value);
  }
}

String _formatChapterHeading(int chapterNumber, String rawTitle) {
  final trimmed = rawTitle.trim();
  if (_existingChapterPrefixPattern.hasMatch(trimmed)) {
    return trimmed;
  }
  final numStr = chapterNumber.toString().padLeft(2, '0');
  return '第$numStr章 $trimmed';
}

String _buildChapterFileName(
  int chapterNumber,
  String rawTitle,
  Set<String> usedNames,
) {
  final numStr = chapterNumber.toString().padLeft(2, '0');
  final trimmed = rawTitle.trim();
  final safeChapter = _sanitizeFileName(trimmed, fallback: '未命名章节');
  final baseName = _existingChapterPrefixPattern.hasMatch(trimmed)
      ? safeChapter
      : '第$numStr章_$safeChapter';
  if (usedNames.add(baseName)) {
    return '$baseName.md';
  }
  var suffix = 2;
  while (!usedNames.add('${baseName}_$suffix')) {
    suffix++;
  }
  return '${baseName}_$suffix.md';
}

String _formatMarkdownBody(String raw) {
  final normalized = raw.replaceAll('\r\n', '\n').trim();
  if (normalized.isEmpty) return '';
  final paragraphs = normalized
      .split(RegExp(r'\n\s*\n+'))
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();
  return paragraphs.join('\n\n');
}

String _sanitizeFileName(String raw, {required String fallback}) {
  final cleaned = raw
      .trim()
      .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
      .replaceAll(RegExp(r'\s+'), ' ');
  return cleaned.isEmpty ? fallback : cleaned;
}

ProcessResult _createZipArchiveSync({
  required String stagingDir,
  required String sourceFolderName,
  required String sourceFolderPath,
  required String outputZipPath,
}) {
  if (Platform.isWindows) {
    const command =
        r'Add-Type -AssemblyName System.IO.Compression.FileSystem; '
        r'[System.IO.Compression.ZipFile]::CreateFromDirectory('
        r'$env:N0VEL_ZIP_SRC, $env:N0VEL_ZIP_DST, '
        r'[System.IO.Compression.CompressionLevel]::Optimal, '
        r'$true, [System.Text.Encoding]::UTF8)';
    return Process.runSync(
      'powershell',
      ['-NoProfile', '-Command', command],
      environment: {
        'N0VEL_ZIP_SRC': sourceFolderPath,
        'N0VEL_ZIP_DST': outputZipPath,
      },
    );
  }
  return Process.runSync('/usr/bin/zip', [
    '-qr',
    outputZipPath,
    sourceFolderName,
  ], workingDirectory: stagingDir);
}

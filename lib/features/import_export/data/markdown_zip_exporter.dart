import 'dart:io';

import 'zip_utf8_flags.dart';

import '../../../app/state/app_draft_store.dart';
import '../../../app/state/app_workspace_store.dart';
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
}) async {
  final project = workspaceStore.currentProjectOrNull;
  if (project == null) {
    throw StateError('当前没有可导出的作品');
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
    if (workspaceStore.scenes.isNotEmpty) {
      outlineBuf
        ..writeln()
        ..writeln('## 章节目录')
        ..writeln();
      for (var i = 0; i < workspaceStore.scenes.length; i++) {
        final scene = workspaceStore.scenes[i];
        final numStr = (i + 1).toString().padLeft(2, '0');
        final summary = scene.summary.trim();
        outlineBuf.writeln(
          summary.isEmpty
              ? '- 第$numStr章 ${scene.title}'
              : '- 第$numStr章 ${scene.title}：$summary',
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
        charBuf
          ..writeln()
          ..writeln('### ${c.name}');
        if (c.role.trim().isNotEmpty) {
          charBuf
            ..writeln()
            ..writeln('- 定位：${c.role.trim()}');
        }
        if (c.summary.trim().isNotEmpty) {
          charBuf
            ..writeln()
            ..writeln(c.summary.trim());
        }
        if (c.need.trim().isNotEmpty) {
          charBuf
            ..writeln()
            ..writeln('- 核心需求：${c.need.trim()}');
        }
        if (c.note.trim().isNotEmpty) {
          charBuf
            ..writeln()
            ..writeln('- 备注：${c.note.trim()}');
        }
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
        buf
          ..writeln()
          ..writeln('### ${node.title}');
        if (node.summary.trim().isNotEmpty) {
          buf
            ..writeln()
            ..writeln(node.summary.trim());
        }
      }
      File(
        '${rootDir.path}/细纲.md',
      ).writeAsStringSync('${buf.toString().trim()}\n');
      fileCount++;
    }

    if (settingNodes.isNotEmpty) {
      final buf = StringBuffer()..writeln('# 设定资料');
      for (final node in settingNodes) {
        buf
          ..writeln()
          ..writeln('### ${node.title}');
        if (node.type.trim().isNotEmpty) {
          buf
            ..writeln()
            ..writeln('- 分类：${node.type.trim()}');
        }
        if (node.location.trim().isNotEmpty) {
          buf
            ..writeln()
            ..writeln('- 地点：${node.location.trim()}');
        }
        if (node.summary.trim().isNotEmpty) {
          buf
            ..writeln()
            ..writeln(node.summary.trim());
        }
      }
      File(
        '${rootDir.path}/设定资料.md',
      ).writeAsStringSync('${buf.toString().trim()}\n');
      fileCount++;
    }

    final scenes = workspaceStore.scenes;
    if (scenes.isNotEmpty) {
      final chaptersDir = Directory('${rootDir.path}/正文')
        ..createSync(recursive: true);
      for (var i = 0; i < scenes.length; i++) {
        final scene = scenes[i];
        final numStr = (i + 1).toString().padLeft(2, '0');
        final rawBody = await draftStore.readTextForScope(
          '${project.id}::${scene.id}',
        );
        final formattedBody = _formatMarkdownBody(rawBody);
        final safeChapter = _sanitizeFileName(scene.title, fallback: '未命名章节');
        final chapterFile = File(
          '${chaptersDir.path}/第$numStr章_$safeChapter.md',
        );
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
      chapterCount: scenes.length,
      characterCount: characters.length,
      worldNodeCount: workspaceStore.worldNodes.length,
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
}) async {
  final project = workspaceStore.currentProjectOrNull;
  if (project == null) {
    throw StateError('当前没有可导出的作品');
  }
  if (!outputDirectory.existsSync()) {
    outputDirectory.createSync(recursive: true);
  }

  final scenes = workspaceStore.scenes;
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
    characters: workspaceStore.characters,
    worldNodes: workspaceStore.worldNodes,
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
  final outputFile = File('${outputDirectory.path}/$safeTitle.$ext').absolute;
  outputFile.writeAsStringSync(exported);
  return outputFile;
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

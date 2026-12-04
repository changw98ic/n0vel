import 'dart:io';

typedef LocalFilePickerOverride =
    Future<List<String>> Function({required bool pickFolder});

LocalFilePickerOverride? debugLocalFilePickerOverride;

const _supportedTextExtensions = <String>{'.txt', '.md', '.markdown'};

Future<List<String>> pickLocalImportPaths({required bool pickFolder}) async {
  final override = debugLocalFilePickerOverride;
  if (override != null) {
    return override(pickFolder: pickFolder);
  }
  if (Platform.isMacOS) {
    final script = pickFolder
        ? 'POSIX path of (choose folder with prompt "选择包含小说文稿、大纲或设定的文件夹")'
        : '''
set chosen to choose file of type {"public.plain-text", "net.daringfireball.markdown", "txt", "md"} with prompt "选择要导入的 .txt 或 .md 文件（可多选）" with multiple selections allowed
set out to ""
repeat with f in chosen
  set out to out & (POSIX path of f) & linefeed
end repeat
return out
''';
    final result = await Process.run('osascript', ['-e', script]);
    if (result.exitCode != 0) return const <String>[];
    return (result.stdout as String)
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }
  if (Platform.isLinux) {
    final args = pickFolder
        ? ['--file-selection', '--directory']
        : ['--file-selection', '--multiple', '--separator=\n'];
    final result = await Process.run('zenity', args);
    if (result.exitCode != 0) return const <String>[];
    return (result.stdout as String)
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }
  return const <String>[];
}

Future<List<File>> collectSupportedTextFiles(List<String> rawPaths) async {
  final files = <File>[];
  final seen = <String>{};
  for (final raw in rawPaths) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    final type = FileSystemEntity.typeSync(trimmed);
    if (type == FileSystemEntityType.file) {
      final file = File(trimmed);
      if (_isSupportedTextFile(file.path) && seen.add(file.absolute.path)) {
        files.add(file);
      }
    } else if (type == FileSystemEntityType.directory) {
      final dir = Directory(trimmed);
      for (final entity in dir.listSync(recursive: true, followLinks: false)) {
        if (entity is File &&
            _isSupportedTextFile(entity.path) &&
            seen.add(entity.absolute.path)) {
          files.add(entity);
        }
      }
    }
  }
  files.sort((a, b) => _naturalCompare(a.path, b.path));
  return files;
}

bool _isSupportedTextFile(String path) {
  final lower = path.toLowerCase();
  for (final ext in _supportedTextExtensions) {
    if (lower.endsWith(ext)) return true;
  }
  return false;
}

final _numberChunkPattern = RegExp(r'(\d+|\D+)');

int _naturalCompare(String a, String b) {
  final aParts = _numberChunkPattern
      .allMatches(a.toLowerCase())
      .map((m) => m.group(0)!)
      .toList();
  final bParts = _numberChunkPattern
      .allMatches(b.toLowerCase())
      .map((m) => m.group(0)!)
      .toList();
  final len = aParts.length < bParts.length ? aParts.length : bParts.length;
  for (var i = 0; i < len; i++) {
    final an = int.tryParse(aParts[i]);
    final bn = int.tryParse(bParts[i]);
    final cmp = (an != null && bn != null)
        ? an.compareTo(bn)
        : aParts[i].compareTo(bParts[i]);
    if (cmp != 0) return cmp;
  }
  return aParts.length.compareTo(bParts.length);
}

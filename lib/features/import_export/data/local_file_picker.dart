import 'dart:io';

typedef LocalFilePickerOverride =
    Future<List<String>> Function({required bool pickFolder});

typedef ExportDirectoryPickerOverride = Future<String?> Function();

LocalFilePickerOverride? debugLocalFilePickerOverride;
ExportDirectoryPickerOverride? debugExportDirectoryPickerOverride;

const _supportedTextExtensions = <String>{'.txt', '.md', '.markdown'};

class LocalFilePickerException implements Exception {
  const LocalFilePickerException(this.message);

  final String message;

  @override
  String toString() => message;
}

Future<ProcessResult> _runLinuxFileDialog({
  required List<String> zenityArgs,
  required List<String> kdialogArgs,
}) async {
  try {
    return await Process.run('zenity', zenityArgs);
  } on ProcessException {
    try {
      return await Process.run('kdialog', kdialogArgs);
    } on ProcessException {
      throw const LocalFilePickerException(
        '未检测到系统文件选择器（zenity / kdialog），请安装 zenity 或直接在页面输入本地路径。',
      );
    }
  }
}

Future<List<String>> pickLocalImportPaths({required bool pickFolder}) async {
  final override = debugLocalFilePickerOverride;
  if (override != null) {
    return override(pickFolder: pickFolder);
  }
  if (Platform.isMacOS) {
    final script = pickFolder
        ? 'POSIX path of (choose folder with prompt "选择包含小说正文、大纲或设定的文件夹")'
        : '''
set chosen to choose file of type {"public.zip-archive", "zip", "public.plain-text", "net.daringfireball.markdown", "txt", "md"} with prompt "选择要导入的 .zip 压缩包或 .md / .txt 文件（可多选）" with multiple selections allowed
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
    final result = await _runLinuxFileDialog(
      zenityArgs: pickFolder
          ? ['--file-selection', '--directory']
          : ['--file-selection', '--multiple', '--separator=\n'],
      kdialogArgs: pickFolder
          ? ['--getexistingdirectory', Directory.current.path]
          : [
              '--getopenfilename',
              Directory.current.path,
              '*.zip *.md *.markdown *.txt',
              '--multiple',
              '--separate-output',
            ],
    );
    if (result.exitCode != 0) return const <String>[];
    return (result.stdout as String)
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }
  if (Platform.isWindows) {
    final script = pickFolder
        ? r'''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.FolderBrowserDialog
$dialog.Description = "选择包含小说正文、大纲或设定的文件夹"
if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  Write-Output $dialog.SelectedPath
}
'''
        : r'''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.Title = "选择要导入的 .zip 压缩包或 .md / .txt 文件（可多选）"
$dialog.Multiselect = $true
$dialog.Filter = "小说文稿与压缩包 (*.zip;*.md;*.markdown;*.txt)|*.zip;*.md;*.markdown;*.txt|所有文件 (*.*)|*.*"
if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  foreach ($f in $dialog.FileNames) { Write-Output $f }
}
''';
    final result = await Process.run('powershell', [
      '-NoProfile',
      '-STA',
      '-Command',
      script,
    ]);
    if (result.exitCode != 0) return const <String>[];
    return (result.stdout as String)
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }
  return const <String>[];
}

Future<String?> pickLocalExportDirectory() async {
  final override = debugExportDirectoryPickerOverride;
  if (override != null) {
    return override();
  }
  if (Platform.isMacOS) {
    const script = 'POSIX path of (choose folder with prompt "选择导出文件保存位置")';
    final result = await Process.run('osascript', ['-e', script]);
    if (result.exitCode != 0) return null;
    final path = (result.stdout as String).trim();
    return path.isEmpty ? null : path;
  }
  if (Platform.isLinux) {
    final result = await _runLinuxFileDialog(
      zenityArgs: ['--file-selection', '--directory'],
      kdialogArgs: ['--getexistingdirectory', Directory.current.path],
    );
    if (result.exitCode != 0) return null;
    final path = (result.stdout as String).trim();
    return path.isEmpty ? null : path;
  }
  if (Platform.isWindows) {
    const script = r'''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.FolderBrowserDialog
$dialog.Description = "选择导出文件保存位置"
if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  Write-Output $dialog.SelectedPath
}
''';
    final result = await Process.run('powershell', [
      '-NoProfile',
      '-STA',
      '-Command',
      script,
    ]);
    if (result.exitCode != 0) return null;
    final path = (result.stdout as String).trim();
    return path.isEmpty ? null : path;
  }
  return null;
}

class CollectedImportFiles {
  const CollectedImportFiles({
    required this.files,
    required this.tempDirectories,
    required this.unreadableFiles,
  });

  final List<File> files;
  final List<Directory> tempDirectories;
  final List<String> unreadableFiles;

  void cleanup() {
    for (final dir in tempDirectories) {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    }
  }
}

CollectedImportFiles collectImportFilesSync(List<String> rawPaths) {
  final files = <File>[];
  final seen = <String>{};
  final tempDirs = <Directory>[];
  final unreadableFiles = <String>[];

  void addDirectory(Directory dir) {
    for (final entity in dir.listSync(recursive: true, followLinks: false)) {
      if (entity is File &&
          !_isIgnoredArchiveEntry(entity.path) &&
          _isSupportedTextFile(entity.path) &&
          seen.add(entity.absolute.path)) {
        files.add(entity);
      }
    }
  }

  for (final raw in rawPaths) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    final type = FileSystemEntity.typeSync(trimmed);
    if (type == FileSystemEntityType.file) {
      final file = File(trimmed);
      if (file.path.toLowerCase().endsWith('.zip')) {
        final extracted = Directory.systemTemp.createTempSync(
          'n0vel_zip_import_',
        );
        final unzipResult = _extractZipArchiveSync(file.path, extracted.path);
        if (unzipResult.exitCode == 0) {
          tempDirs.add(extracted);
          addDirectory(extracted);
        } else {
          unreadableFiles.add(file.path);
          if (extracted.existsSync()) {
            extracted.deleteSync(recursive: true);
          }
        }
      } else if (_isSupportedTextFile(file.path) &&
          seen.add(file.absolute.path)) {
        files.add(file);
      }
    } else if (type == FileSystemEntityType.directory) {
      addDirectory(Directory(trimmed));
    } else if (type == FileSystemEntityType.notFound) {
      unreadableFiles.add(trimmed);
    }
  }
  files.sort((a, b) => _naturalCompare(a.path, b.path));
  return CollectedImportFiles(
    files: files,
    tempDirectories: tempDirs,
    unreadableFiles: unreadableFiles,
  );
}

Future<List<File>> collectSupportedTextFiles(List<String> rawPaths) async {
  return collectImportFilesSync(rawPaths).files;
}

ProcessResult _extractZipArchiveSync(String zipPath, String destinationDir) {
  if (Platform.isWindows) {
    const command =
        r'Add-Type -AssemblyName System.IO.Compression.FileSystem; '
        r'[System.IO.Compression.ZipFile]::ExtractToDirectory('
        r'$env:N0VEL_ZIP_SRC, $env:N0VEL_ZIP_DST, '
        r'[System.Text.Encoding]::UTF8)';
    return Process.runSync(
      'powershell',
      ['-NoProfile', '-Command', command],
      environment: {'N0VEL_ZIP_SRC': zipPath, 'N0VEL_ZIP_DST': destinationDir},
    );
  }
  if (Platform.isMacOS) {
    return Process.runSync('/usr/bin/ditto', [
      '-x',
      '-k',
      zipPath,
      destinationDir,
    ]);
  }
  return Process.runSync(
    '/usr/bin/unzip',
    ['-oq', zipPath, '-d', destinationDir],
    environment: {'LC_ALL': 'C.UTF-8', 'LANG': 'C.UTF-8'},
  );
}

bool _isIgnoredArchiveEntry(String path) {
  final normalized = path.replaceAll('\\', '/');
  if (normalized.contains('/__MACOSX/')) return true;
  final name = normalized.split('/').last;
  return name.startsWith('._') || name.startsWith('.');
}

bool _isSupportedTextFile(String path) {
  final lower = path.toLowerCase();
  for (final ext in _supportedTextExtensions) {
    if (lower.endsWith(ext)) return true;
  }
  return false;
}

final _numberChunkPattern = RegExp(r'(\d+|\D+)');
final _chineseChapterNumberPattern = RegExp(r'第([零〇一二三四五六七八九十百千万两]+)([章回节卷])');

int? parseChineseNumeral(String raw) {
  const digits = <String, int>{
    '零': 0,
    '〇': 0,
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
  const units = <String, int>{'十': 10, '百': 100, '千': 1000, '万': 10000};
  var total = 0;
  var section = 0;
  var current = 0;
  for (final rune in raw.runes) {
    final ch = String.fromCharCode(rune);
    if (digits.containsKey(ch)) {
      current = current * 10 + digits[ch]!;
    } else if (units.containsKey(ch)) {
      final unit = units[ch]!;
      if (unit == 10000) {
        section = (section + current) == 0 ? 1 : section + current;
        total += section * unit;
        section = 0;
      } else {
        final factor = current == 0 ? 1 : current;
        section += factor * unit;
      }
      current = 0;
    } else {
      return null;
    }
  }
  return total + section + current;
}

String _normalizeChapterNumbersForSort(String input) {
  return input.replaceAllMapped(_chineseChapterNumberPattern, (match) {
    final value = parseChineseNumeral(match.group(1)!);
    if (value == null) return match.group(0)!;
    return '第$value${match.group(2)!}';
  });
}

int _naturalCompare(String a, String b) {
  final aParts = _numberChunkPattern
      .allMatches(_normalizeChapterNumbersForSort(a.toLowerCase()))
      .map((m) => m.group(0)!)
      .toList();
  final bParts = _numberChunkPattern
      .allMatches(_normalizeChapterNumbersForSort(b.toLowerCase()))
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

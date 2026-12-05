import 'dart:io';

Future<String?> loadAppEnvFile(String fileName) async {
  final file = _findEnvFile(fileName);
  if (file == null) {
    return null;
  }
  return file.readAsString();
}

String? loadAppEnvFileSync(String fileName) {
  final file = _findEnvFile(fileName);
  if (file == null) {
    return null;
  }
  return file.readAsStringSync();
}

File? _findEnvFile(String fileName) {
  final visited = <String>{};
  for (final start in _candidateDirectories()) {
    var current = start;
    while (visited.add(current.path)) {
      final candidate = File(
        '${current.path}${Platform.pathSeparator}$fileName',
      );
      if (candidate.existsSync()) {
        return candidate;
      }

      final parent = current.parent;
      if (parent.path == current.path) {
        break;
      }
      current = parent;
    }
  }
  return null;
}

Iterable<Directory> _candidateDirectories() sync* {
  yield Directory.current;

  final executableDir = File(Platform.resolvedExecutable).parent;
  if (executableDir.path != Directory.current.path) {
    yield executableDir;
  }
}

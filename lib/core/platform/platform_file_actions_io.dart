import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<String> saveTextFile({
  required String fileName,
  required String content,
  String? subdirectory,
}) async {
  final file = await _createOutputFile(fileName, subdirectory);
  await file.writeAsString(content);
  return file.path;
}

Future<String> saveBinaryFile({
  required String fileName,
  required List<int> bytes,
  String? subdirectory,
  String? mimeType,
}) async {
  final file = await _createOutputFile(fileName, subdirectory);
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

Future<List<int>?> readBytesFromPath(String path) async {
  final file = File(path);
  if (!await file.exists()) {
    return null;
  }
  return file.readAsBytes();
}

Future<File> _createOutputFile(String fileName, String? subdirectory) async {
  final baseDir = await getApplicationDocumentsDirectory();
  final outputDir = subdirectory == null || subdirectory.isEmpty
      ? baseDir
      : Directory(p.join(baseDir.path, subdirectory));
  if (!await outputDir.exists()) {
    await outputDir.create(recursive: true);
  }
  return File(p.join(outputDir.path, fileName));
}

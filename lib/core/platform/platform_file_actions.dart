import 'platform_file_actions_stub.dart'
    if (dart.library.html) 'platform_file_actions_web.dart'
    if (dart.library.io) 'platform_file_actions_io.dart'
    as actions;

Future<String> saveTextFile({
  required String fileName,
  required String content,
  String? subdirectory,
}) {
  return actions.saveTextFile(
    fileName: fileName,
    content: content,
    subdirectory: subdirectory,
  );
}

Future<String> saveBinaryFile({
  required String fileName,
  required List<int> bytes,
  String? subdirectory,
  String? mimeType,
}) {
  return actions.saveBinaryFile(
    fileName: fileName,
    bytes: bytes,
    subdirectory: subdirectory,
    mimeType: mimeType,
  );
}

Future<List<int>?> readBytesFromPath(String path) =>
    actions.readBytesFromPath(path);

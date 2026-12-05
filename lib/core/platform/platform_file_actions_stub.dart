Future<String> saveTextFile({
  required String fileName,
  required String content,
  String? subdirectory,
}) {
  throw UnsupportedError('Saving files is not supported on this platform.');
}

Future<String> saveBinaryFile({
  required String fileName,
  required List<int> bytes,
  String? subdirectory,
  String? mimeType,
}) {
  throw UnsupportedError('Saving files is not supported on this platform.');
}

Future<List<int>?> readBytesFromPath(String path) async => null;
